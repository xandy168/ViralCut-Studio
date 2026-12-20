#!/usr/bin/env python3
"""Generate a complete, valid ViralCutStudio.xcodeproj (project.pbxproj + xcscheme)
matching project.yml so the project can be opened directly in Xcode on macOS
even before installing XcodeGen.

Note: On macOS, you can still regenerate at any time via `xcodegen generate --spec project.yml`.
"""

from __future__ import annotations

import hashlib
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parent.parent
XCODEPROJ = ROOT / "ViralCutStudio.xcodeproj"
PBXPROJ = XCODEPROJ / "project.pbxproj"
SCHEME_DIR = XCODEPROJ / "xcshareddata" / "xcschemes"
SCHEME_PATH = SCHEME_DIR / "ViralCutStudio.xcscheme"

SAFE_UNQUOTED = re.compile(r"^[A-Za-z0-9_./]+$")


def oid(seed: str) -> str:
    """Deterministic 24-character uppercase hex Xcode object ID."""
    return hashlib.sha1(f"viralcut:{seed}".encode("utf-8")).hexdigest()[:24].upper()


def q(val: str) -> str:
    """Quote string according to Apple OpenStep plist syntax."""
    if val == "" or not SAFE_UNQUOTED.match(val):
        escaped = val.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")
        return f'"{escaped}"'
    return val


def fmt_dict(d: dict[str, Any], indent: int = 0) -> str:
    pad = "\t" * indent
    inner = "\t" * (indent + 1)
    lines = ["{"]
    for k, v in d.items():
        lines.append(f"{inner}{q(k)} = {fmt_val(v, indent + 1)};")
    lines.append(f"{pad}}}")
    return "\n".join(lines)


def fmt_list(lst: list[Any], indent: int = 0) -> str:
    pad = "\t" * indent
    inner = "\t" * (indent + 1)
    lines = ["("]
    for item in lst:
        lines.append(f"{inner}{fmt_val(item, indent + 1)},")
    lines.append(f"{pad})")
    return "\n".join(lines)


def fmt_val(v: Any, indent: int = 0) -> str:
    if isinstance(v, dict):
        return fmt_dict(v, indent)
    if isinstance(v, list):
        return fmt_list(v, indent)
    if isinstance(v, bool):
        return "YES" if v else "NO"
    if isinstance(v, int):
        return str(v)
    return q(str(v))


def last_known_file_type(path: Path) -> str:
    suffix = path.suffix.lower()
    if suffix == ".swift":
        return "sourcecode.swift"
    if suffix == ".xcassets":
        return "folder.assetcatalog"
    if suffix == ".plist":
        return "text.plist.xml"
    if suffix == ".entitlements":
        return "text.plist.entitlements"
    if suffix == ".xcprivacy":
        return "text.xml"
    if suffix == ".yml" or suffix == ".yaml":
        return "text.yaml"
    if suffix == ".md":
        return "net.daringfireball.markdown"
    return "text"


def build_project() -> tuple[str, str]:
    objects: dict[str, dict[str, Any]] = {}
    comments: dict[str, str] = {}

    def add(obj_id: str, data: dict[str, Any], comment: str = "") -> str:
        if obj_id in objects:
            raise ValueError(f"Duplicate object ID {obj_id} ({comment})")
        objects[obj_id] = data
        if comment:
            comments[obj_id] = comment
        return obj_id

    # Helper to build hierarchical PBXGroups from relative paths under ROOT
    file_refs: dict[str, str] = {}
    group_ids: dict[str, str] = {}
    group_children: dict[str, list[str]] = {}

    def ensure_group(rel_dir: str) -> str:
        if rel_dir in group_ids:
            return group_ids[rel_dir]
        gid = oid(f"group:{rel_dir}")
        name = Path(rel_dir).name if rel_dir else "ViralCutStudio"
        group_ids[rel_dir] = gid
        group_children[rel_dir] = []
        add(
            gid,
            {
                "isa": "PBXGroup",
                "children": group_children[rel_dir],
                "path": name if rel_dir else None,
                "sourceTree": "<group>",
            },
            comment=name,
        )
        if rel_dir:
            parent_rel = str(Path(rel_dir).parent)
            if parent_rel == ".":
                parent_rel = ""
            parent_id = ensure_group(parent_rel)
            if gid not in group_children[parent_rel]:
                group_children[parent_rel].append(gid)
        return gid

    def add_file_ref(rel_path: str) -> str:
        if rel_path in file_refs:
            return file_refs[rel_path]
        p = ROOT / rel_path
        if not p.exists():
            raise FileNotFoundError(f"Missing expected file: {p}")
        parent_rel = str(Path(rel_path).parent)
        if parent_rel == ".":
            parent_rel = ""
        ensure_group(parent_rel)

        fid = oid(f"fileref:{rel_path}")
        file_refs[rel_path] = fid
        add(
            fid,
            {
                "isa": "PBXFileReference",
                "lastKnownFileType": last_known_file_type(p),
                "path": p.name,
                "sourceTree": "<group>",
            },
            comment=p.name,
        )
        group_children[parent_rel].append(fid)
        return fid

    def add_build_file(seed: str, file_ref_id: str, label: str, settings: dict[str, Any] | None = None) -> str:
        bf_id = oid(f"buildfile:{seed}")
        entry: dict[str, Any] = {
            "isa": "PBXBuildFile",
            "fileRef": file_ref_id,
        }
        if settings:
            entry["settings"] = settings
        return add(bf_id, entry, comment=label)

    # Create root group
    main_group_id = ensure_group("")

    # Register top-level config files for visibility in Xcode
    for top_file in ["project.yml", "Package.swift", "README.md"]:
        if (ROOT / top_file).exists():
            add_file_ref(top_file)

    # Collect products group
    products_group_id = oid("group:__Products__")
    products_children: list[str] = []
    add(
        products_group_id,
        {
            "isa": "PBXGroup",
            "children": products_children,
            "name": "Products",
            "sourceTree": "<group>",
        },
        comment="Products",
    )
    group_children[""].append(products_group_id)

    # Module definitions (name -> source dir, deps, bundle id)
    modules = [
        ("ViralCutCore", "Modules/Core", [], "com.ymlego.viralcut.core"),
        ("ViralCutYouTube", "Modules/YouTube", ["ViralCutCore"], "com.ymlego.viralcut.youtube"),
        ("ViralCutAIClip", "Modules/AIClip", ["ViralCutCore"], "com.ymlego.viralcut.aiclip"),
        ("ViralCutVideoGen", "Modules/VideoGen", ["ViralCutCore"], "com.ymlego.viralcut.videogen"),
        ("ViralCutEditsBridge", "Modules/EditsBridge", ["ViralCutCore"], "com.ymlego.viralcut.editsbridge"),
        ("ViralCutInsta360", "Modules/Insta360", ["ViralCutCore"], "com.ymlego.viralcut.insta360"),
        (
            "ViralCutPublishing",
            "Modules/Publishing",
            ["ViralCutCore", "ViralCutYouTube", "ViralCutInsta360"],
            "com.ymlego.viralcut.publishing",
        ),
    ]

    # Collect App files
    app_swift_files = sorted(
        str(p.relative_to(ROOT)) for p in (ROOT / "App").rglob("*.swift")
    )
    app_assets_rel = "App/Resources/Assets.xcassets"
    app_privacy_rel = "App/PrivacyInfo.xcprivacy"
    app_info_rel = "App/Info.plist"
    app_entitlements_rel = "App/ViralCutStudio.entitlements"
    launch_agent_rel = "App/LaunchAgent/com.ymlego.viralcut.hourly.plist"

    for rel in app_swift_files + [app_assets_rel, app_privacy_rel, app_info_rel, app_entitlements_rel, launch_agent_rel]:
        add_file_ref(rel)

    # Collect Test files
    test_swift_files = sorted(
        str(p.relative_to(ROOT)) for p in (ROOT / "Tests").rglob("*.swift")
    )
    for rel in test_swift_files:
        add_file_ref(rel)

    # Collect Module files
    module_swift_map: dict[str, list[str]] = {}
    for mod_name, mod_dir, _, _ in modules:
        files = sorted(str(p.relative_to(ROOT)) for p in (ROOT / mod_dir).rglob("*.swift"))
        module_swift_map[mod_name] = files
        for rel in files:
            add_file_ref(rel)

    # Helper to make Debug/Release XCConfigurationList
    def make_config_list(seed: str, debug_settings: dict[str, Any], release_settings: dict[str, Any]) -> str:
        dbg_id = oid(f"cfg:{seed}:Debug")
        rel_id = oid(f"cfg:{seed}:Release")
        add(
            dbg_id,
            {"isa": "XCBuildConfiguration", "buildSettings": debug_settings, "name": "Debug"},
            comment="Debug",
        )
        add(
            rel_id,
            {"isa": "XCBuildConfiguration", "buildSettings": release_settings, "name": "Release"},
            comment="Release",
        )
        list_id = oid(f"cfglist:{seed}")
        return add(
            list_id,
            {
                "isa": "XCConfigurationList",
                "buildConfigurations": [dbg_id, rel_id],
                "defaultConfigurationIsVisible": 0,
                "defaultConfigurationName": "Release",
            },
            comment=f"Build configuration list for {seed}",
        )

    # Project-level settings
    proj_common = {
        "ALWAYS_SEARCH_USER_PATHS": False,
        "CLANG_ENABLE_MODULES": True,
        "CLANG_ENABLE_OBJC_ARC": True,
        "CODE_SIGN_STYLE": "Automatic",
        "COMBINE_HIDPI_IMAGES": True,
        "CURRENT_PROJECT_VERSION": "1",
        "DEAD_CODE_STRIPPING": True,
        "DEVELOPMENT_TEAM": "",
        "ENABLE_HARDENED_RUNTIME": True,
        "ENABLE_STRICT_OBJC_MSGSEND": True,
        "ENABLE_USER_SCRIPT_SANDBOXING": True,
        "GCC_NO_COMMON_BLOCKS": True,
        "MACOSX_DEPLOYMENT_TARGET": "15.0",
        "MARKETING_VERSION": "1.0.0",
        "SDKROOT": "macosx",
        "STRING_CATALOG_GENERATE_SYMBOLS": True,
        "SWIFT_STRICT_CONCURRENCY": "complete",
        "SWIFT_VERSION": "6.0",
    }
    proj_debug = {
        **proj_common,
        "DEBUG_INFORMATION_FORMAT": "dwarf",
        "ENABLE_TESTABILITY": True,
        "GCC_DYNAMIC_NO_PIC": False,
        "GCC_OPTIMIZATION_LEVEL": "0",
        "MTL_ENABLE_DEBUG_INFO": "INCLUDE_SOURCE",
        "ONLY_ACTIVE_ARCH": True,
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG",
        "SWIFT_OPTIMIZATION_LEVEL": "-Onone",
    }
    proj_release = {
        **proj_common,
        "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym",
        "ENABLE_NS_ASSERTIONS": False,
        "MTL_ENABLE_DEBUG_INFO": False,
        "SWIFT_COMPILATION_MODE": "wholemodule",
        "SWIFT_OPTIMIZATION_LEVEL": "-O",
        "VALIDATE_PRODUCT": True,
    }
    proj_id = oid("project:ViralCutStudio")
    proj_cfg_list_id = make_config_list("PBXProject ViralCutStudio", proj_debug, proj_release)

    target_ids: dict[str, str] = {}
    product_ref_ids: dict[str, str] = {}

    def make_target_dependency(owner: str, dep_target_name: str) -> str:
        proxy_id = oid(f"proxy:{owner}->{dep_target_name}")
        add(
            proxy_id,
            {
                "isa": "PBXContainerItemProxy",
                "containerPortal": proj_id,
                "proxyType": 1,
                "remoteGlobalIDString": target_ids[dep_target_name],
                "remoteInfo": dep_target_name,
            },
            comment=f"PBXContainerItemProxy",
        )
        dep_id = oid(f"dep:{owner}->{dep_target_name}")
        return add(
            dep_id,
            {
                "isa": "PBXTargetDependency",
                "target": target_ids[dep_target_name],
                "targetProxy": proxy_id,
            },
            comment=f"PBXTargetDependency",
        )

    # 1. Pre-allocate target IDs & product refs so cross-target references work
    for mod_name, _, _, _ in modules:
        target_ids[mod_name] = oid(f"target:{mod_name}")
        pref = oid(f"product:{mod_name}.framework")
        product_ref_ids[mod_name] = pref
        add(
            pref,
            {
                "isa": "PBXFileReference",
                "explicitFileType": "wrapper.framework",
                "includeInIndex": 0,
                "path": f"{mod_name}.framework",
                "sourceTree": "BUILT_PRODUCTS_DIR",
            },
            comment=f"{mod_name}.framework",
        )
        products_children.append(pref)

    target_ids["ViralCutStudio"] = oid("target:ViralCutStudio")
    app_pref = oid("product:ViralCut Studio.app")
    product_ref_ids["ViralCutStudio"] = app_pref
    add(
        app_pref,
        {
            "isa": "PBXFileReference",
            "explicitFileType": "wrapper.application",
            "includeInIndex": 0,
            "path": "ViralCut Studio.app",
            "sourceTree": "BUILT_PRODUCTS_DIR",
        },
        comment="ViralCut Studio.app",
    )
    products_children.append(app_pref)

    target_ids["ViralCutStudioTests"] = oid("target:ViralCutStudioTests")
    test_pref = oid("product:ViralCutStudioTests.xctest")
    product_ref_ids["ViralCutStudioTests"] = test_pref
    add(
        test_pref,
        {
            "isa": "PBXFileReference",
            "explicitFileType": "wrapper.cfbundle",
            "includeInIndex": 0,
            "path": "ViralCutStudioTests.xctest",
            "sourceTree": "BUILT_PRODUCTS_DIR",
        },
        comment="ViralCutStudioTests.xctest",
    )
    products_children.append(test_pref)

    # 2. Build module framework targets
    all_target_ids: list[str] = []
    for mod_name, _, deps, bundle_id in modules:
        src_bf = [
            add_build_file(f"{mod_name}:src:{r}", file_refs[r], Path(r).name)
            for r in module_swift_map[mod_name]
        ]
        src_phase = add(
            oid(f"phase:{mod_name}:sources"),
            {"isa": "PBXSourcesBuildPhase", "buildActionMask": 2147483647, "files": src_bf, "runOnlyForDeploymentPostprocessing": 0},
            comment="Sources",
        )

        fw_bf = [
            add_build_file(f"{mod_name}:fw:{d}", product_ref_ids[d], f"{d}.framework in Frameworks")
            for d in deps
        ]
        fw_phase = add(
            oid(f"phase:{mod_name}:frameworks"),
            {"isa": "PBXFrameworksBuildPhase", "buildActionMask": 2147483647, "files": fw_bf, "runOnlyForDeploymentPostprocessing": 0},
            comment="Frameworks",
        )

        res_phase = add(
            oid(f"phase:{mod_name}:resources"),
            {"isa": "PBXResourcesBuildPhase", "buildActionMask": 2147483647, "files": [], "runOnlyForDeploymentPostprocessing": 0},
            comment="Resources",
        )

        dep_entries = [make_target_dependency(mod_name, d) for d in deps]
        settings = {
            "BUILD_LIBRARY_FOR_DISTRIBUTION": False,
            "DEFINES_MODULE": True,
            "DYLIB_COMPATIBILITY_VERSION": "1",
            "DYLIB_CURRENT_VERSION": "1",
            "DYLIB_INSTALL_NAME_BASE": "@rpath",
            "ENABLE_APP_SANDBOX": True,
            "ENABLE_HARDENED_RUNTIME": True,
            "GENERATE_INFOPLIST_FILE": True,
            "INSTALL_PATH": "$(LOCAL_LIBRARY_DIR)/Frameworks",
            "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/../Frameworks", "@loader_path/Frameworks"],
            "PRODUCT_BUNDLE_IDENTIFIER": bundle_id,
            "PRODUCT_NAME": "$(TARGET_NAME:c99extidentifier)",
            "SKIP_INSTALL": True,
        }
        cfg_list = make_config_list(mod_name, settings, settings)
        add(
            target_ids[mod_name],
            {
                "isa": "PBXNativeTarget",
                "buildConfigurationList": cfg_list,
                "buildPhases": [src_phase, fw_phase, res_phase],
                "buildRules": [],
                "dependencies": dep_entries,
                "name": mod_name,
                "productName": mod_name,
                "productReference": product_ref_ids[mod_name],
                "productType": "com.apple.product-type.framework",
            },
            comment=mod_name,
        )
        all_target_ids.append(target_ids[mod_name])

    # 3. Build main app target: ViralCutStudio
    mod_names = [m[0] for m in modules]
    app_src_bf = [
        add_build_file(f"app:src:{r}", file_refs[r], Path(r).name)
        for r in app_swift_files
    ]
    app_src_phase = add(
        oid("phase:ViralCutStudio:sources"),
        {"isa": "PBXSourcesBuildPhase", "buildActionMask": 2147483647, "files": app_src_bf, "runOnlyForDeploymentPostprocessing": 0},
        comment="Sources",
    )

    app_fw_bf = [
        add_build_file(f"app:fw:{m}", product_ref_ids[m], f"{m}.framework in Frameworks")
        for m in mod_names
    ]
    app_fw_phase = add(
        oid("phase:ViralCutStudio:frameworks"),
        {"isa": "PBXFrameworksBuildPhase", "buildActionMask": 2147483647, "files": app_fw_bf, "runOnlyForDeploymentPostprocessing": 0},
        comment="Frameworks",
    )

    app_res_bf = [
        add_build_file("app:res:assets", file_refs[app_assets_rel], "Assets.xcassets in Resources"),
        add_build_file("app:res:privacy", file_refs[app_privacy_rel], "PrivacyInfo.xcprivacy in Resources"),
    ]
    app_res_phase = add(
        oid("phase:ViralCutStudio:resources"),
        {"isa": "PBXResourcesBuildPhase", "buildActionMask": 2147483647, "files": app_res_bf, "runOnlyForDeploymentPostprocessing": 0},
        comment="Resources",
    )

    app_embed_bf = [
        add_build_file(
            f"app:embed:{m}",
            product_ref_ids[m],
            f"{m}.framework in Embed Frameworks",
            settings={"ATTRIBUTES": ["CodeSignOnCopy", "RemoveHeadersOnCopy"]},
        )
        for m in mod_names
    ]
    app_embed_phase = add(
        oid("phase:ViralCutStudio:embed_frameworks"),
        {
            "isa": "PBXCopyFilesBuildPhase",
            "buildActionMask": 2147483647,
            "dstPath": "",
            "dstSubfolderSpec": 10,
            "files": app_embed_bf,
            "name": "Embed Frameworks",
            "runOnlyForDeploymentPostprocessing": 0,
        },
        comment="Embed Frameworks",
    )

    app_agent_bf = [
        add_build_file(
            "app:agent:plist",
            file_refs[launch_agent_rel],
            "com.ymlego.viralcut.hourly.plist in Copy LaunchAgent",
        )
    ]
    app_agent_phase = add(
        oid("phase:ViralCutStudio:copy_launchagent"),
        {
            "isa": "PBXCopyFilesBuildPhase",
            "buildActionMask": 2147483647,
            "dstPath": "Contents/Library/LaunchAgents",
            "dstSubfolderSpec": 1,
            "files": app_agent_bf,
            "name": "Copy LaunchAgent",
            "runOnlyForDeploymentPostprocessing": 0,
        },
        comment="Copy LaunchAgent",
    )

    app_deps = [make_target_dependency("ViralCutStudio", m) for m in mod_names]
    app_common = {
        "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
        "CODE_SIGN_ENTITLEMENTS": app_entitlements_rel,
        "ENABLE_APP_SANDBOX": True,
        "ENABLE_HARDENED_RUNTIME": True,
        "GENERATE_INFOPLIST_FILE": False,
        "INFOPLIST_FILE": app_info_rel,
        "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/../Frameworks"],
        "LS_APPLICATION_CATEGORY_TYPE": "public.app-category.video",
        "PRODUCT_BUNDLE_IDENTIFIER": "com.ymlego.viralcut.studio",
        "PRODUCT_MODULE_NAME": "ViralCutStudio",
        "PRODUCT_NAME": "ViralCut Studio",
        "REGISTER_APP_GROUPS": False,
    }
    app_cfg_list = make_config_list("ViralCutStudio", app_common, {**app_common, "VALIDATE_PRODUCT": True})
    add(
        target_ids["ViralCutStudio"],
        {
            "isa": "PBXNativeTarget",
            "buildConfigurationList": app_cfg_list,
            "buildPhases": [app_src_phase, app_fw_phase, app_res_phase, app_embed_phase, app_agent_phase],
            "buildRules": [],
            "dependencies": app_deps,
            "name": "ViralCutStudio",
            "productName": "ViralCut Studio",
            "productReference": product_ref_ids["ViralCutStudio"],
            "productType": "com.apple.product-type.application",
        },
        comment="ViralCutStudio",
    )
    all_target_ids.append(target_ids["ViralCutStudio"])

    # 4. Build Unit Test target: ViralCutStudioTests
    test_src_bf = [
        add_build_file(f"tests:src:{r}", file_refs[r], Path(r).name)
        for r in test_swift_files
    ]
    test_src_phase = add(
        oid("phase:ViralCutStudioTests:sources"),
        {"isa": "PBXSourcesBuildPhase", "buildActionMask": 2147483647, "files": test_src_bf, "runOnlyForDeploymentPostprocessing": 0},
        comment="Sources",
    )
    test_fw_bf = [
        add_build_file(f"tests:fw:{m}", product_ref_ids[m], f"{m}.framework in Frameworks")
        for m in mod_names
    ]
    test_fw_phase = add(
        oid("phase:ViralCutStudioTests:frameworks"),
        {"isa": "PBXFrameworksBuildPhase", "buildActionMask": 2147483647, "files": test_fw_bf, "runOnlyForDeploymentPostprocessing": 0},
        comment="Frameworks",
    )
    test_res_phase = add(
        oid("phase:ViralCutStudioTests:resources"),
        {"isa": "PBXResourcesBuildPhase", "buildActionMask": 2147483647, "files": [], "runOnlyForDeploymentPostprocessing": 0},
        comment="Resources",
    )
    test_deps = [make_target_dependency("ViralCutStudioTests", m) for m in mod_names]
    test_settings = {
        "BUNDLE_LOADER": "",
        "ENABLE_HARDENED_RUNTIME": True,
        "GENERATE_INFOPLIST_FILE": True,
        "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/../Frameworks", "@loader_path/../Frameworks"],
        "PRODUCT_BUNDLE_IDENTIFIER": "com.ymlego.viralcut.tests",
        "PRODUCT_NAME": "$(TARGET_NAME)",
    }
    test_cfg_list = make_config_list("ViralCutStudioTests", test_settings, test_settings)
    add(
        target_ids["ViralCutStudioTests"],
        {
            "isa": "PBXNativeTarget",
            "buildConfigurationList": test_cfg_list,
            "buildPhases": [test_src_phase, test_fw_phase, test_res_phase],
            "buildRules": [],
            "dependencies": test_deps,
            "name": "ViralCutStudioTests",
            "productName": "ViralCutStudioTests",
            "productReference": product_ref_ids["ViralCutStudioTests"],
            "productType": "com.apple.product-type.bundle.unit-test",
        },
        comment="ViralCutStudioTests",
    )
    all_target_ids.append(target_ids["ViralCutStudioTests"])

    # Clean up None values inside root PBXGroup
    root_group_obj = objects[main_group_id]
    if root_group_obj.get("path") is None:
        del root_group_obj["path"]

    # Sort children in every group nicely (folders first, then files alphabetically)
    for rel_dir, children in group_children.items():
        children.sort(key=lambda cid: (0 if objects[cid]["isa"] == "PBXGroup" else 1, objects[cid].get("path") or objects[cid].get("name") or ""))

    # Root PBXProject object
    target_attributes = {
        tid: {"CreatedOnToolsVersion": "16.0"} for tid in all_target_ids
    }
    add(
        proj_id,
        {
            "isa": "PBXProject",
            "attributes": {
                "BuildIndependentTargetsInParallel": 1,
                "LastSwiftUpdateCheck": "1600",
                "LastUpgradeCheck": "1600",
                "TargetAttributes": target_attributes,
            },
            "buildConfigurationList": proj_cfg_list_id,
            "compatibilityVersion": "Xcode 14.0",
            "developmentRegion": "zh-Hant",
            "hasScannedForEncodings": 0,
            "knownRegions": ["zh-Hant", "en", "Base"],
            "mainGroup": main_group_id,
            "productRefGroup": products_group_id,
            "projectDirPath": "",
            "projectRoot": "",
            "targets": all_target_ids,
        },
        comment="Project object",
    )

    # Render pbxproj cleanly
    lines = [
        "// !$*UTF8*$!",
        "{",
        "\tarchiveVersion = 1;",
        "\tclasses = {",
        "\t};",
        "\tobjectVersion = 56;",
        "\tobjects = {",
    ]
    for key in sorted(objects.keys()):
        obj = objects[key]
        isa = obj["isa"]
        comment = comments.get(key, isa)
        key_repr = f"{key} /* {comment} */"
        body = fmt_dict(obj, indent=2)
        lines.append(f"\t\t{key_repr} = {body};")
    lines.extend([
        "\t};",
        f"\trootObject = {proj_id} /* Project object */;",
        "}",
        "",
    ])
    pbxproj_text = "\n".join(lines)

    # Render shared scheme ViralCutStudio.xcscheme
    app_tid = target_ids["ViralCutStudio"]
    test_tid = target_ids["ViralCutStudioTests"]
    scheme_xml = f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1600"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{app_tid}"
               BuildableName = "ViralCut Studio.app"
               BlueprintName = "ViralCutStudio"
               ReferencedContainer = "container:ViralCutStudio.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "NO"
            buildForProfiling = "NO"
            buildForArchiving = "NO"
            buildForAnalyzing = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{test_tid}"
               BuildableName = "ViralCutStudioTests.xctest"
               BlueprintName = "ViralCutStudioTests"
               ReferencedContainer = "container:ViralCutStudio.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES"
      codeCoverageEnabled = "YES">
      <Testables>
         <TestableReference
            skipped = "NO">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{test_tid}"
               BuildableName = "ViralCutStudioTests.xctest"
               BlueprintName = "ViralCutStudioTests"
               ReferencedContainer = "container:ViralCutStudio.xcodeproj">
            </BuildableReference>
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{app_tid}"
            BuildableName = "ViralCut Studio.app"
            BlueprintName = "ViralCutStudio"
            ReferencedContainer = "container:ViralCutStudio.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{app_tid}"
            BuildableName = "ViralCut Studio.app"
            BlueprintName = "ViralCutStudio"
            ReferencedContainer = "container:ViralCutStudio.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
"""

    # Validate referential integrity before writing
    validate_pbxproj(pbxproj_text, objects, scheme_xml, target_ids)
    return pbxproj_text, scheme_xml


def validate_pbxproj(
    text: str,
    objects: dict[str, dict[str, Any]],
    scheme_xml: str,
    target_ids: dict[str, str],
) -> None:
    # Check balanced braces & parens outside quoted strings/comments
    stripped = re.sub(r"/\*.*?\*/", "", text)
    stripped = re.sub(r"//.*", "", stripped)
    stripped = re.sub(r'"(?:\\.|[^"\\])*"', '""', stripped)
    if stripped.count("{") != stripped.count("}"):
        raise AssertionError("Unbalanced braces in project.pbxproj")
    if stripped.count("(") != stripped.count(")"):
        raise AssertionError("Unbalanced parens in project.pbxproj")

    # Every 24-hex ID referenced must exist in objects
    refs = set(re.findall(r"\b[0-9A-F]{24}\b", text))
    missing = refs - set(objects.keys())
    if missing:
        raise AssertionError(f"Dangling object IDs in project.pbxproj: {sorted(missing)[:5]}")

    # Verify XML scheme and BlueprintIdentifiers
    tree = ET.fromstring(scheme_xml)
    scheme_ids = {
        el.attrib["BlueprintIdentifier"]
        for el in tree.iter("BuildableReference")
    }
    if not scheme_ids.issubset(set(target_ids.values())):
        raise AssertionError(f"Scheme references unknown target IDs: {scheme_ids - set(target_ids.values())}")


def main() -> None:
    pbxproj_text, scheme_xml = build_project()
    SCHEME_DIR.mkdir(parents=True, exist_ok=True)
    PBXPROJ.write_text(pbxproj_text, encoding="utf-8")
    SCHEME_PATH.write_text(scheme_xml, encoding="utf-8")

    # Report summary
    obj_count = len(re.findall(r"^\t\t[0-9A-F]{24} /\*", pbxproj_text, re.M))
    print(f"[OK] Generated {PBXPROJ.relative_to(ROOT)} ({len(pbxproj_text)} bytes, {obj_count} objects)")
    print(f"[OK] Generated {SCHEME_PATH.relative_to(ROOT)}")
    print("[OK] Strict referential integrity, brace/paren balance, and scheme XML verified")


if __name__ == "__main__":
    main()
