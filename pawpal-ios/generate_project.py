#!/usr/bin/env python3
"""生成 Summer 的 Xcode 项目文件（无需 xcodegen）。"""
import os, uuid

ROOT = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(ROOT, "Summer")
PROJ = os.path.join(ROOT, "Summer.xcodeproj")
os.makedirs(PROJ, exist_ok=True)

def uid(s):
    # 稳定的 24 位十六进制 ID
    import hashlib
    return hashlib.md5(s.encode()).hexdigest().upper()[:24]

swift_files = []
for dirpath, _, files in os.walk(SRC):
    for f in sorted(files):
        if f.endswith(".swift"):
            swift_files.append(os.path.relpath(os.path.join(dirpath, f), ROOT))
swift_files.sort()
# 资源使用 Asset Catalog（Image("hero") 等通过它解析）
asset_catalog = "Summer/Resources/Assets.xcassets"
resource_paths = [asset_catalog]

ui_test_dir = os.path.join(ROOT, "SummerUITests")
ui_test_files = sorted(
    os.path.join("SummerUITests", f) for f in os.listdir(ui_test_dir)
    if f.endswith(".swift") and os.path.isfile(os.path.join(ui_test_dir, f))
) if os.path.isdir(ui_test_dir) else []

all_files = swift_files + ui_test_files + resource_paths

# --- 对象定义 ---
objects = {}

def add(oid, isa, fields):
    lines = [f"\t\t{oid} /* {fields.pop('_name', isa)} */ = {{"]
    lines.append(f"\t\t\tisa = {isa};")
    for k, v in fields.items():
        lines.append(f"\t\t\t{k} = {v};")
    lines.append("\t\t};")
    objects[oid] = "\n".join(lines)

# 文件引用
file_refs = {}
for path in all_files:
    oid = uid("file:" + path)
    name = os.path.basename(path)
    ftype = "sourcecode.swift" if path.endswith(".swift") else "folder.assetcatalog"
    # Swift 文件相对 Summer/ 分组保留子目录；资源相对 Resources/ 分组
    is_swift = path.endswith(".swift")
    is_ui_test = path in ui_test_files
    if is_ui_test:
        ref_path = os.path.basename(path)
        group_dir = os.path.join(ROOT, "SummerUITests")
    elif is_swift:
        ref_path = os.path.relpath(os.path.join(ROOT, path), SRC)
        group_dir = SRC
    else:
        ref_path = name
        group_dir = os.path.join(SRC, "Resources")
    resolved = os.path.normpath(os.path.join(group_dir, ref_path))
    assert os.path.exists(resolved), f"生成的工程文件路径无效: {resolved}"
    add(oid, "PBXFileReference", {
        "_name": name,
        "lastKnownFileType": ftype,
        "name": f'"{name}"',
        "path": f'"{ref_path}"',
        "sourceTree": '"<group>"',
    })
    file_refs[path] = oid

# 构建文件
build_files = {}
for path in all_files:
    oid = uid("build:" + path)
    add(oid, "PBXBuildFile", {"_name": os.path.basename(path), "fileRef": f"{file_refs[path]} /* {os.path.basename(path)} */"})
    build_files[path] = oid

src_build = " ".join(f"{build_files[p]} /* {os.path.basename(p)} in Sources */," for p in swift_files)
ui_src_build = " ".join(f"{build_files[p]} /* {os.path.basename(p)} in Sources */," for p in ui_test_files)
res_build = "\n\t\t\t".join(f"{build_files[p]} /* {os.path.basename(p)} in Resources */," for p in resource_paths)

# 分组
main_group = uid("group:main")
src_group = uid("group:src")
res_group = uid("group:res")
ui_group = uid("group:uitests")
products = uid("group:products")

src_children = "\n\t\t\t".join(f"{file_refs[p]} /* {os.path.basename(p)} */," for p in swift_files)
res_children = "\n\t\t\t".join(f"{file_refs[p]} /* {os.path.basename(p)} */," for p in resource_paths)
ui_children = "\n\t\t\t".join(f"{file_refs[p]} /* {os.path.basename(p)} */," for p in ui_test_files)

def arr(items):
    return "(\n\t\t\t" + items + "\n\t\t)"

ui_group_lines = f"{ui_group} /* SummerUITests */,\n\t\t\t" if ui_test_files else ""
add(main_group, "PBXGroup", {
    "_name": "Main Group",
    "children": arr(f"{src_group} /* Summer */,\n\t\t\t{ui_group_lines}{products} /* Products */,"),
    "sourceTree": '"<group>"',
})
add(src_group, "PBXGroup", {
    "_name": "Summer",
    "children": arr(f"{src_children}\n\t\t\t{res_group} /* Resources */,"),
    "path": '"Summer"',
    "sourceTree": '"<group>"',
})
add(res_group, "PBXGroup", {
    "_name": "Resources",
    "children": arr(res_children),
    "path": '"Resources"',
    "sourceTree": '"<group>"',
})
ui_product_line = f",\n\t\t\t{uid('file:product:uitest')} /* SummerUITests.xctest */," if ui_test_files else ""
add(products, "PBXGroup", {
    "_name": "Products",
    "children": arr(f"{uid('file:product')} /* Summer.app */{ui_product_line}"),
    "sourceTree": '"<group>"',
})

if ui_test_files:
    add(ui_group, "PBXGroup", {
        "_name": "SummerUITests",
        "children": arr(ui_children),
        "path": '"SummerUITests"',
        "sourceTree": '"<group>"',
    })

product_ref = uid("file:product")
add(product_ref, "PBXFileReference", {
    "_name": "Summer.app",
    "explicitFileType": '"wrapper.application"',
    "includeInIndex": "0",
    "path": '"Summer.app"',
    "sourceTree": '"BUILT_PRODUCTS_DIR"',
})

# 构建阶段
sources_phase = uid("phase:sources")
frameworks_phase = uid("phase:frameworks")
resources_phase = uid("phase:resources")
add(sources_phase, "PBXSourcesBuildPhase", {
    "_name": "Sources",
    "buildActionMask": "2147483647",
    "files": arr(src_build),
    "runOnlyForDeploymentPostprocessing": "0",
})
add(frameworks_phase, "PBXFrameworksBuildPhase", {
    "_name": "Frameworks",
    "buildActionMask": "2147483647",
    "files": "(\n\t\t)",
    "runOnlyForDeploymentPostprocessing": "0",
})
add(resources_phase, "PBXResourcesBuildPhase", {
    "_name": "Resources",
    "buildActionMask": "2147483647",
    "files": arr(res_build),
    "runOnlyForDeploymentPostprocessing": "0",
})

if ui_test_files:
    ui_product_ref = uid("file:product:uitest")
    add(ui_product_ref, "PBXFileReference", {
        "_name": "SummerUITests.xctest",
        "explicitFileType": '"wrapper.cfbundle"',
        "includeInIndex": "0",
        "path": '"SummerUITests.xctest"',
        "sourceTree": '"BUILT_PRODUCTS_DIR"',
    })
    ui_sources_phase = uid("phase:ui:sources")
    ui_frameworks_phase = uid("phase:ui:frameworks")
    ui_resources_phase = uid("phase:ui:resources")
    add(ui_sources_phase, "PBXSourcesBuildPhase", {
        "_name": "Sources",
        "buildActionMask": "2147483647",
        "files": arr(ui_src_build),
        "runOnlyForDeploymentPostprocessing": "0",
    })
    add(ui_frameworks_phase, "PBXFrameworksBuildPhase", {
        "_name": "Frameworks",
        "buildActionMask": "2147483647",
        "files": "(\n\t\t)",
        "runOnlyForDeploymentPostprocessing": "0",
    })
    add(ui_resources_phase, "PBXResourcesBuildPhase", {
        "_name": "Resources",
        "buildActionMask": "2147483647",
        "files": "(\n\t\t)",
        "runOnlyForDeploymentPostprocessing": "0",
    })

# Target
target = uid("target:summer")
add(target, "PBXNativeTarget", {
    "_name": "Summer",
    "buildConfigurationList": f"{uid('conf:list:target')} /* Build configuration list for PBXNativeTarget \"Summer\" */",
    "buildPhases": arr(f"{sources_phase} /* Sources */,\n\t\t\t{frameworks_phase} /* Frameworks */,\n\t\t\t{resources_phase} /* Resources */,"),
    "buildRules": "(\n\t\t)",
    "dependencies": "(\n\t\t)",
    "name": '"Summer"',
    "productName": '"Summer"',
    "productReference": f"{product_ref} /* Summer.app */",
    "productType": '"com.apple.product-type.application"',
})

ui_target = uid("target:uitests")
if ui_test_files:
    add(uid("dep:app"), "PBXTargetDependency", {
        "_name": "PBXTargetDependency",
        "target": f"{target} /* Summer */",
    })
    add(ui_target, "PBXNativeTarget", {
        "_name": "SummerUITests",
        "buildConfigurationList": f"{uid('conf:list:uitest')} /* Build configuration list for PBXNativeTarget \"SummerUITests\" */",
        "buildPhases": arr(f"{uid('phase:ui:sources')} /* Sources */,\n\t\t\t{uid('phase:ui:frameworks')} /* Frameworks */,\n\t\t\t{uid('phase:ui:resources')} /* Resources */,"),
        "buildRules": "(\n\t\t)",
        "dependencies": arr(f"{uid('dep:app')} /* PBXTargetDependency */,"),
        "name": '"SummerUITests"',
        "productName": '"SummerUITests"',
        "productReference": f"{uid('file:product:uitest')} /* SummerUITests.xctest */",
        "productType": '"com.apple.product-type.bundle.ui-testing"',
    })

project_targets = f"{target} /* Summer */," + (f"\n\t\t\t{ui_target} /* SummerUITests */," if ui_test_files else "")
project_attrs_extra = (f"\n\t\t\t\t{ui_target} = {{\n\t\t\t\t\tCreatedOnToolsVersion = 27.0;\n\t\t\t\t\tTestTargetID = {target};\n\t\t\t\t}};" if ui_test_files else "")

project = uid("project")
add(project, "PBXProject", {
    "_name": "Project object",
    "attributes": "{\n\t\t\tBuildIndependentTargetsInParallel = 1;\n\t\t\tLastUpgradeCheck = 2700;\n\t\t\tTargetAttributes = {\n\t\t\t\t" + target + " = {\n\t\t\t\t\tCreatedOnToolsVersion = 27.0;\n\t\t\t\t};" + project_attrs_extra + "\n\t\t\t};\n\t\t}",
    "buildConfigurationList": f"{uid('conf:list:project')} /* Build configuration list for PBXProject \"Summer\" */",
    "compatibilityVersion": '"Xcode 16.0"',
    "developmentRegion": '"en"',
    "hasScannedForEncodings": "0",
    "knownRegions": "(\n\t\t\ten,\n\t\t\tBase,\n\t\t\t\"zh-Hans\",\n\t\t)",
    "mainGroup": f"{main_group} /* Main Group */",
    "productRefGroup": f"{products} /* Products */",
    "projectDirPath": '""',
    "projectRoot": '""',
    "targets": arr(project_targets),
})

def build_settings(is_target, is_debug, kind="app"):
    d = {
        'ASSETCATALOG_COMPILER_APPICON_NAME': '"AppIcon"',
        'CODE_SIGN_STYLE': '"Automatic"',
        'CURRENT_PROJECT_VERSION': '"1"',
        'GENERATE_INFOPLIST_FILE': 'YES',
        'INFOPLIST_KEY_UIApplicationSceneManifest_Generation': 'YES',
        'INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents': 'YES',
        'INFOPLIST_KEY_UILaunchScreen_Generation': 'YES',
        'INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad': '"UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight"',
        'INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone': '"UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight"',
        'INFOPLIST_KEY_Localization': '"en"',
        'PRODUCT_BUNDLE_IDENTIFIER': '"com.summer.walkdog"',
        'PRODUCT_NAME': '"$(TARGET_NAME)"',
        'SWIFT_EMIT_LOC_STRINGS': 'YES',
        'SWIFT_VERSION': '"5.0"',
        'TARGETED_DEVICE_FAMILY': '"1,2"',
        'IPHONEOS_DEPLOYMENT_TARGET': '"17.0"',
        'SDKROOT': '"iphoneos"',
    }
    if is_target:
        d['INFOPLIST_KEY_CFBundleDisplayName'] = '"Summer"'
        d['INFOPLIST_FILE'] = '"Summer/Info.plist"'
        d['GENERATE_INFOPLIST_FILE'] = 'NO'
    if kind == "uitest":
        d.pop('INFOPLIST_FILE', None)
        d.pop('ASSETCATALOG_COMPILER_APPICON_NAME', None)
        d['GENERATE_INFOPLIST_FILE'] = 'YES'
        d['PRODUCT_BUNDLE_IDENTIFIER'] = '"com.summer.walkdogUITests"'
        d['TEST_TARGET_NAME'] = '"Summer"'
        d['LD_RUNPATH_SEARCH_PATHS'] = '"$(inherited) @executable_path/Frameworks @loader_path/Frameworks"'
    if is_debug:
        d.update({
            'DEBUG_INFORMATION_FORMAT': '"dwarf"',
            'ENABLE_TESTABILITY': 'YES',
            'GCC_OPTIMIZATION_LEVEL': '0',
            'ONLY_ACTIVE_ARCH': 'YES',
            'SWIFT_OPTIMIZATION_LEVEL': '"-Onone"',
        })
    else:
        d.update({
            'DEBUG_INFORMATION_FORMAT': '"dwarf-with-dsym"',
            'SWIFT_COMPILATION_MODE': '"wholemodule"',
            'SWIFT_OPTIMIZATION_LEVEL': '"-O"',
            'VALIDATE_PRODUCT': 'YES',
        })
    return "\n".join(f"\t\t\t\t{k} = {v};" for k, v in d.items())

def add_config(oid, name, is_target, is_debug, kind="app"):
    common = {
        "_name": name,
        "buildSettings": "{\n" + build_settings(is_target, is_debug, kind) + "\n\t\t\t}",
        "name": f'"{name}"',
    }
    add(oid, "XCBuildConfiguration", common)

for suffix, dbg in [("Debug", True), ("Release", False)]:
    add_config(uid(f"conf:project:{suffix}"), suffix, False, dbg)
    add_config(uid(f"conf:target:{suffix}"), suffix, True, dbg)
    if ui_test_files:
        add_config(uid(f"conf:uitest:{suffix}"), suffix, True, dbg, kind="uitest")

add(uid("conf:list:project"), "XCConfigurationList", {
    "_name": 'Build configuration list for PBXProject "Summer"',
    "buildConfigurations": arr(f"{uid('conf:project:Debug')} /* Debug */,\n\t\t\t{uid('conf:project:Release')} /* Release */,"),
    "defaultConfigurationIsVisible": "0",
    "defaultConfigurationName": '"Release"',
})
add(uid("conf:list:target"), "XCConfigurationList", {
    "_name": 'Build configuration list for PBXNativeTarget "Summer"',
    "buildConfigurations": arr(f"{uid('conf:target:Debug')} /* Debug */,\n\t\t\t{uid('conf:target:Release')} /* Release */,"),
    "defaultConfigurationIsVisible": "0",
    "defaultConfigurationName": '"Release"',
})

if ui_test_files:
    add(uid("conf:list:uitest"), "XCConfigurationList", {
        "_name": 'Build configuration list for PBXNativeTarget "SummerUITests"',
        "buildConfigurations": arr(f"{uid('conf:uitest:Debug')} /* Debug */,\n\t\t\t{uid('conf:uitest:Release')} /* Release */,"),
        "defaultConfigurationIsVisible": "0",
        "defaultConfigurationName": '"Release"',
    })

header = """// !$*UTF8*$!
{
\tarchiveVersion = 1;
\tclasses = {
\t};
\tobjectVersion = 56;
\tobjects = {

"""
footer = "\t};\n\trootObject = " + project + " /* Project object */;\n}\n"


def validate_openstep(text):
    """生成前自检 OpenStep 语法（注释、字符串、字典 ; 与数组 ,），防止写出 Xcode 无法加载的工程。"""
    tokens = []
    i, n = 0, len(text)
    while i < n:
        c = text[i]
        if c.isspace():
            i += 1
            continue
        if text.startswith("//", i):
            j = text.find("\n", i)
            i = n if j < 0 else j + 1
            continue
        if text.startswith("/*", i):
            j = text.find("*/", i)
            assert j >= 0, "注释未闭合"
            i = j + 2
            continue
        if c == '"':
            j = i + 1
            while j < n:
                if text[j] == "\\":
                    j += 2
                    continue
                if text[j] == '"':
                    break
                j += 1
            assert j < n, "字符串引号未闭合"
            tokens.append("STR")
            i = j + 1
            continue
        if c in "{}()=;,":
            tokens.append(c)
            i += 1
            continue
        j = i
        while j < n and (text[j].isalnum() or text[j] in "_.$/-"):
            j += 1
        assert j > i, f"非法字符 {c!r} 位于偏移 {i}"
        tokens.append("ID")
        i = j

    pos = 0

    def parse_val():
        nonlocal pos
        assert pos < len(tokens), "意外结束"
        tok = tokens[pos]
        if tok == "{":
            pos += 1
            while pos < len(tokens) and tokens[pos] != "}":
                assert tokens[pos] in ("ID", "STR"), f"字典键非法: {tokens[pos]}"
                pos += 1
                assert tokens[pos] == "="
                pos += 1
                parse_val()
                assert tokens[pos] == ";", "字典项缺少分号 ;"
                pos += 1
            assert pos < len(tokens)
            pos += 1
        elif tok == "(":
            pos += 1
            while pos < len(tokens) and tokens[pos] != ")":
                parse_val()
                if tokens[pos] == ",":
                    pos += 1
                else:
                    assert tokens[pos] == ")", "数组项缺少逗号 ,"
            pos += 1
        elif tok in ("ID", "STR"):
            pos += 1
        else:
            raise AssertionError(f"非法 token {tok}")

    parse_val()
    assert pos == len(tokens), f"多余未消费 token: {len(tokens) - pos}"

with open(os.path.join(PROJ, "project.pbxproj"), "w") as f:
    content = header + "\n".join(objects[oid] for oid in sorted(objects)) + "\n" + footer
    validate_openstep(content)
    f.write(content)

print("Generated:", os.path.join(PROJ, "project.pbxproj"))
print("Swift files:", len(swift_files))
print("Asset catalogs:", len(resource_paths))
