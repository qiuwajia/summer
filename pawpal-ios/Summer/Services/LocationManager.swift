import Foundation
import CoreLocation
import Combine

/// 轻量实时定位封装：负责权限申请、持续定位回调与权限拒绝状态暴露。
final class LocationManager: NSObject, ObservableObject {
    @Published private(set) var currentLocation: CLLocation?
    @Published private(set) var authorizationStatus: CLAuthorizationStatus = .notDetermined
    @Published private(set) var isLocating = false
    @Published private(set) var lastErrorMessage: String?

    private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyBest
        authorizationStatus = manager.authorizationStatus
    }

    func requestCurrentLocation() {
        lastErrorMessage = nil
        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            isLocating = true
            manager.startUpdatingLocation()
        case .denied, .restricted:
            lastErrorMessage = "定位权限未开启，请前往系统设置允许「使用 App 期间」定位"
        @unknown default:
            break
        }
    }

    func stopUpdating() {
        isLocating = false
        manager.stopUpdatingLocation()
    }
}

extension LocationManager: CLLocationManagerDelegate {
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        authorizationStatus = manager.authorizationStatus
        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            lastErrorMessage = nil
            isLocating = true
            manager.startUpdatingLocation()
        case .denied, .restricted:
            isLocating = false
            lastErrorMessage = "定位权限未开启，请前往系统设置允许「使用 App 期间」定位"
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let latest = locations.last else { return }
        // 过滤精度异常的粗定位（如 ±500m~50km 基站缓存定位）或过旧缓存，避免先跳到错误坐标
        guard latest.horizontalAccuracy >= 0, latest.horizontalAccuracy <= 200 else { return }
        currentLocation = latest
        isLocating = false
        lastErrorMessage = nil
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        let nsError = error as NSError
        // CLError.locationUnknown 在冷启动搜星阶段常见，属于瞬态，不打扰用户
        if nsError.domain == kCLErrorDomain && nsError.code == CLError.locationUnknown.rawValue {
            return
        }
        isLocating = false
        lastErrorMessage = "暂时无法获取位置，请确认定位服务已开启并稍后重试"
    }
}
