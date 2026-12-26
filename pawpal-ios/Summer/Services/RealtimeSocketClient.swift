import Foundation

/// 基于 URLSessionWebSocketTask 的原生实时推送客户端：
/// - 支持断线指数退避自动重连（1s -> 2s -> ... -> 15s 上限）
/// - 每 20 秒发送应用层 ping 保活
@MainActor
final class RealtimeSocketClient {
    var onEvent: ((CloudRealtimeEvent) -> Void)?
    var onConnectionChange: ((Bool) -> Void)?

    private var task: URLSessionWebSocketTask?
    private var urlSession: URLSession?
    private var currentToken: String?
    private var baseURLString: String = ""
    private var reconnectAttempt = 0
    private var reconnectTask: Task<Void, Never>?
    private var heartbeatTask: Task<Void, Never>?
    private var generation: Int = 0

    func connect(baseURLString: String, token: String) {
        disconnect()
        self.baseURLString = baseURLString
        self.currentToken = token
        generation += 1
        openSocket(generation: generation)
    }

    func disconnect() {
        generation += 1
        reconnectTask?.cancel()
        reconnectTask = nil
        heartbeatTask?.cancel()
        heartbeatTask = nil
        task?.cancel(with: .normalClosure, reason: nil)
        task = nil
        urlSession?.invalidateAndCancel()
        urlSession = nil
        currentToken = nil
        onConnectionChange?(false)
    }

    private func openSocket(generation gen: Int) {
        guard gen == generation, let token = currentToken,
              let url = CloudEndpointResolver.webSocketURL(baseURLString: baseURLString, token: token) else {
            return
        }

        let session = URLSession(configuration: .default)
        let wsTask = session.webSocketTask(with: url)
        self.urlSession = session
        self.task = wsTask
        wsTask.resume()
        receiveLoop(task: wsTask, generation: gen)
        startHeartbeat(generation: gen)
    }

    private func receiveLoop(task wsTask: URLSessionWebSocketTask, generation gen: Int) {
        wsTask.receive { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self, gen == self.generation else { return }
                switch result {
                case .success(let message):
                    self.reconnectAttempt = 0
                    self.onConnectionChange?(true)
                    self.startHeartbeatIfNeeded(generation: gen)
                    if case .string(let text) = message, let data = text.data(using: .utf8) {
                        self.onEvent?(CloudRealtimeEvent.parse(from: data))
                    } else if case .data(let data) = message {
                        self.onEvent?(CloudRealtimeEvent.parse(from: data))
                    }
                    self.receiveLoop(task: wsTask, generation: gen)
                case .failure:
                    self.handleDisconnect(generation: gen)
                }
            }
        }
    }

    private func handleDisconnect(generation gen: Int) {
        guard gen == generation, currentToken != nil else { return }
        onConnectionChange?(false)
        heartbeatTask?.cancel()
        heartbeatTask = nil
        scheduleReconnect(generation: gen)
    }

    private func scheduleReconnect(generation gen: Int) {
        reconnectTask?.cancel()
        let delays: [UInt64] = [1, 2, 4, 8, 15]
        let seconds = delays[min(reconnectAttempt, delays.count - 1)]
        reconnectAttempt += 1
        reconnectTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
            guard !Task.isCancelled, let self, gen == self.generation, self.currentToken != nil else { return }
            self.openSocket(generation: gen)
        }
    }

    private func startHeartbeatIfNeeded(generation gen: Int) {
        guard heartbeatTask == nil else { return }
        startHeartbeat(generation: gen)
    }

    private func startHeartbeat(generation gen: Int) {
        heartbeatTask?.cancel()
        heartbeatTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 20_000_000_000)
                guard !Task.isCancelled, let self, gen == self.generation, let task = self.task else { return }
                task.send(.string("{\"type\":\"ping\"}")) { _ in }
            }
        }
    }
}
