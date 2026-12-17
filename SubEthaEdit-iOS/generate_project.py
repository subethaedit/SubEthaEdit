#!/usr/bin/env python3
"""Generates SubEthaEdit-iOS.xcodeproj.

The iOS app compiles the networking and collaboration sources of the Mac app
(TCMBEEP, TCMMillionMonkeys, TCMFoundation and a few files around them)
directly from ../SubEthaEdit-Mac/Source, plus its own sources in Sources/.

Run it again after adding or removing files:

    python3 SubEthaEdit-iOS/generate_project.py

Object identifiers are derived from file paths so the output is stable.
"""

import hashlib
import os

HERE = os.path.dirname(os.path.abspath(__file__))
MAC_SOURCE = os.path.join(HERE, "..", "SubEthaEdit-Mac", "Source")
PROJECT = os.path.join(HERE, "SubEthaEdit-iOS.xcodeproj")

# Shared sources, relative to SubEthaEdit-Mac/Source.
SHARED_DIRECTORIES = ["TCMBEEP", "TCMMillionMonkeys", "TCMFoundation"]
SHARED_EXCLUDED = {
    # not part of the Mac target either
    "TCMBEEP/TCMBEEPAuthenticationClient.m",
    "TCMBEEP/TCMBEEPSASLProfile.m",
    "TCMMillionMonkeys/TCMMMSessionFoundationHelper.m",
    # replaced by TCMMMSessionUIKitHelper
    "TCMMillionMonkeys/TCMMMSessionAppKitHelper.m",
}
SHARED_FILES = [
    "TCMBEEPSessionXMLParser.m",
    "TCMBEEPMessageXMLPayloadParser.m",
    "TextOperation.m",
    "SelectionOperation.m",
    "UserChangeOperation.m",
    "SessionProfile.m",
    "HandshakeProfile.m",
    "GenericSASLProfile.m",
    "TCMHost.m",
    "SEEConnection.m",
    "SEEConnectionManager.m",
    "PreferenceKeys.m",
    "TCMMMLogStatisticsEntry.m",
    "TCMMMLogStatisticsDataPoint.m",
    "NSObject+TCMArcLifecycleAdditions.m",
    "NSOperationQueue+TCMAdditions.m",
]
# Same as in SubEthaEdit.xcodeproj.
NON_ARC = {
    "TextOperation.m",
    "SelectionOperation.m",
    "PreferenceKeys.m",
    "TCMMillionMonkeys/TCMMMOperation.m",
    "TCMFoundation/NSDictionaryTCMAdditions.m",
}

IOS_GROUPS = ["Sources/App", "Sources/Core", "Sources/Support"]
SOURCE_EXTENSIONS = {".m": "sourcecode.c.objc", ".swift": "sourcecode.swift"}
HEADER_TYPE = "sourcecode.c.h"


def oid(*parts):
    return hashlib.md5("/".join(parts).encode()).hexdigest()[:24].upper()


def quote(value):
    if value and all(c.isalnum() or c in "._/" for c in value):
        return value
    return '"' + value.replace("\\", "\\\\").replace('"', '\\"') + '"'


def shared_sources():
    files = []
    for directory in SHARED_DIRECTORIES:
        for name in sorted(os.listdir(os.path.join(MAC_SOURCE, directory))):
            path = directory + "/" + name
            if name.endswith(".m") and path not in SHARED_EXCLUDED:
                files.append(path)
    for path in SHARED_FILES:
        assert os.path.exists(os.path.join(MAC_SOURCE, path)), path
        files.append(path)
    return files


def ios_files(group):
    result = []
    for root, _, names in os.walk(os.path.join(HERE, group)):
        for name in sorted(names):
            ext = os.path.splitext(name)[1]
            if ext in SOURCE_EXTENSIONS or ext in (".h", ".pch"):
                result.append(os.path.relpath(os.path.join(root, name), os.path.join(HERE, group)))
    return sorted(result)


def main():
    objects = {}
    build_files = []

    def add(identifier, body):
        objects[identifier] = body

    def file_ref(key, path, file_type, name=None):
        identifier = oid("ref", key)
        fields = {"isa": "PBXFileReference", "lastKnownFileType": file_type, "path": quote(path), "sourceTree": '"<group>"'}
        if name:
            fields["name"] = quote(name)
        add(identifier, fields)
        return identifier

    def build_file(key, ref, flags=None):
        identifier = oid("build", key)
        fields = {"isa": "PBXBuildFile", "fileRef": ref}
        if flags:
            fields["settings"] = "{COMPILER_FLAGS = %s; }" % quote(flags)
        add(identifier, fields)
        build_files.append(identifier)
        return identifier

    groups = []

    # shared sources
    shared_children = []
    for path in shared_sources():
        ref = file_ref("shared/" + path, path, SOURCE_EXTENSIONS[".m"], name=os.path.basename(path))
        shared_children.append(ref)
        build_file("shared/" + path, ref, "-fno-objc-arc" if path in NON_ARC else None)
    shared_group = oid("group", "shared")
    add(shared_group, {"isa": "PBXGroup", "children": shared_children, "name": "Shared (SubEthaEdit-Mac)",
                       "path": "../SubEthaEdit-Mac/Source", "sourceTree": '"<group>"'})
    groups.append(shared_group)

    # iOS sources
    for group in IOS_GROUPS:
        children = []
        for path in ios_files(group):
            ext = os.path.splitext(path)[1]
            ref = file_ref(group + "/" + path, path, SOURCE_EXTENSIONS.get(ext, HEADER_TYPE))
            children.append(ref)
            if ext in SOURCE_EXTENSIONS:
                build_file(group + "/" + path, ref)
        identifier = oid("group", group)
        add(identifier, {"isa": "PBXGroup", "children": children, "path": quote(group), "sourceTree": '"<group>"'})
        groups.append(identifier)

    # resources
    resource_children = [file_ref("Resources/Info.plist", "Info.plist", "text.plist.xml")]
    resource_build_files = []
    if os.path.isdir(os.path.join(HERE, "Resources", "Assets.xcassets")):
        assets = file_ref("Resources/Assets.xcassets", "Assets.xcassets", "folder.assetcatalog")
        resource_children.append(assets)
        identifier = oid("build", "Resources/Assets.xcassets")
        add(identifier, {"isa": "PBXBuildFile", "fileRef": assets})
        resource_build_files.append(identifier)
    resources_group = oid("group", "Resources")
    add(resources_group, {"isa": "PBXGroup", "children": resource_children, "path": "Resources", "sourceTree": '"<group>"'})
    groups.append(resources_group)

    product = oid("product")
    add(product, {"isa": "PBXFileReference", "explicitFileType": "wrapper.application", "includeInIndex": "0",
                  "path": "SubEthaEdit.app", "sourceTree": "BUILT_PRODUCTS_DIR"})
    products_group = oid("group", "Products")
    add(products_group, {"isa": "PBXGroup", "children": [product], "name": "Products", "sourceTree": '"<group>"'})
    other_scripts = file_ref("generate_project.py", "generate_project.py", "text.script.python")
    main_group = oid("group", "main")
    add(main_group, {"isa": "PBXGroup", "children": groups + [other_scripts, products_group], "sourceTree": '"<group>"'})

    sources_phase = oid("phase", "sources")
    add(sources_phase, {"isa": "PBXSourcesBuildPhase", "buildActionMask": "2147483647", "files": build_files,
                        "runOnlyForDeploymentPostprocessing": "0"})
    frameworks_phase = oid("phase", "frameworks")
    add(frameworks_phase, {"isa": "PBXFrameworksBuildPhase", "buildActionMask": "2147483647", "files": [],
                           "runOnlyForDeploymentPostprocessing": "0"})
    resources_phase = oid("phase", "resources")
    add(resources_phase, {"isa": "PBXResourcesBuildPhase", "buildActionMask": "2147483647", "files": resource_build_files,
                          "runOnlyForDeploymentPostprocessing": "0"})

    mac = "$(SRCROOT)/../SubEthaEdit-Mac/Source"
    target_settings = {
        "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
        "CLANG_ENABLE_MODULES": "YES",
        "CLANG_ENABLE_OBJC_ARC": "YES",
        "CODE_SIGN_STYLE": "Automatic",
        "CURRENT_PROJECT_VERSION": "1",
        "DEVELOPMENT_TEAM": '""',
        "GCC_PRECOMPILE_PREFIX_HEADER": "YES",
        "GCC_PREFIX_HEADER": "Sources/Support/SubEthaEdit-iOS-Prefix.pch",
        "GENERATE_INFOPLIST_FILE": "YES",
        "HEADER_SEARCH_PATHS": "(%s)" % ", ".join(quote(p) for p in [
            "$(SRCROOT)/Sources/Support/Shims", "$(SRCROOT)/Sources/Support", "$(SRCROOT)/Sources/Core",
            mac, mac + "/TCMBEEP", mac + "/TCMMillionMonkeys", mac + "/TCMFoundation"]),
        "INFOPLIST_FILE": "Resources/Info.plist",
        "INFOPLIST_KEY_CFBundleDisplayName": "SubEthaEdit",
        "INFOPLIST_KEY_LSApplicationCategoryType": quote("public.app-category.developer-tools"),
        "INFOPLIST_KEY_NSLocalNetworkUsageDescription": quote(
            "SubEthaEdit looks for people sharing documents on your local network and connects to them."),
        "INFOPLIST_KEY_UIApplicationSceneManifest_Generation": "YES",
        "INFOPLIST_KEY_UILaunchScreen_Generation": "YES",
        "INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad": quote(
            "UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight"),
        "INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone": quote(
            "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight"),
        "IPHONEOS_DEPLOYMENT_TARGET": "17.0",
        "LD_RUNPATH_SEARCH_PATHS": quote("$(inherited) @executable_path/Frameworks"),
        "MARKETING_VERSION": "0.1",
        "PRODUCT_BUNDLE_IDENTIFIER": "de.opensource.SubEthaEdit.iOS",
        "PRODUCT_NAME": "SubEthaEdit",
        "SDKROOT": "iphoneos",
        "SUPPORTED_PLATFORMS": quote("iphoneos iphonesimulator"),
        "SWIFT_EMIT_LOC_STRINGS": "YES",
        "SWIFT_OBJC_BRIDGING_HEADER": "Sources/Support/SubEthaEdit-iOS-Bridging-Header.h",
        "SWIFT_VERSION": "5.0",
        "TARGETED_DEVICE_FAMILY": quote("1,2"),
    }
    project_settings = {
        "ALWAYS_SEARCH_USER_PATHS": "NO",
        "CLANG_ANALYZER_NONNULL": "YES",
        "CLANG_ENABLE_OBJC_WEAK": "YES",
        "CLANG_WARN_DEPRECATED_OBJC_IMPLEMENTATIONS": "YES",
        "COPY_PHASE_STRIP": "NO",
        "ENABLE_STRICT_OBJC_MSGSEND": "YES",
        "GCC_C_LANGUAGE_STANDARD": "gnu17",
        "GCC_NO_COMMON_BLOCKS": "YES",
        "SDKROOT": "iphoneos",
    }
    debug_only = {
        "DEBUG_INFORMATION_FORMAT": "dwarf",
        "ENABLE_TESTABILITY": "YES",
        "GCC_DYNAMIC_NO_PIC": "NO",
        "GCC_OPTIMIZATION_LEVEL": "0",
        "GCC_PREPROCESSOR_DEFINITIONS": quote("DEBUG=1 $(inherited)"),
        "ONLY_ACTIVE_ARCH": "YES",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG",
        "SWIFT_OPTIMIZATION_LEVEL": quote("-Onone"),
    }
    release_only = {
        "DEBUG_INFORMATION_FORMAT": quote("dwarf-with-dsym"),
        "GCC_PREPROCESSOR_DEFINITIONS": quote("TCM_NO_DEBUG NS_BLOCK_ASSERTIONS NDEBUG $(inherited)"),
        "SWIFT_COMPILATION_MODE": "wholemodule",
        "VALIDATE_PRODUCT": "YES",
    }

    def configuration_list(kind, base):
        configs = []
        for name, extra in (("Debug", debug_only), ("Release", release_only)):
            identifier = oid("config", kind, name)
            settings = dict(base)
            if kind == "project":
                settings.update(extra)
            add(identifier, {"isa": "XCBuildConfiguration", "buildSettings": settings, "name": name})
            configs.append(identifier)
        identifier = oid("configlist", kind)
        add(identifier, {"isa": "XCConfigurationList", "buildConfigurations": configs,
                         "defaultConfigurationIsVisible": "0", "defaultConfigurationName": "Release"})
        return identifier

    target = oid("target")
    add(target, {"isa": "PBXNativeTarget", "buildConfigurationList": configuration_list("target", target_settings),
                 "buildPhases": [sources_phase, frameworks_phase, resources_phase], "buildRules": [],
                 "dependencies": [], "name": "SubEthaEdit-iOS", "productName": "SubEthaEdit",
                 "productReference": product, "productType": quote("com.apple.product-type.application")})
    root = oid("project")
    add(root, {"isa": "PBXProject",
               "attributes": "{BuildIndependentTargetsInParallel = 1; LastUpgradeCheck = 2700; }",
               "buildConfigurationList": configuration_list("project", project_settings),
               "compatibilityVersion": quote("Xcode 14.0"), "developmentRegion": "en", "hasScannedForEncodings": "0",
               "knownRegions": ["en", "Base"], "mainGroup": main_group, "productRefGroup": products_group,
               "projectDirPath": '""', "projectRoot": '""', "targets": [target]})

    def render(value, indent):
        if isinstance(value, dict):
            pad = "\t" * (indent + 1)
            return "{\n" + "".join("%s%s = %s;\n" % (pad, quote(k), render(v, indent + 1)) for k, v in sorted(value.items())) + "\t" * indent + "}"
        if isinstance(value, list):
            pad = "\t" * (indent + 1)
            return "(\n" + "".join("%s%s,\n" % (pad, render(v, indent + 1)) for v in value) + "\t" * indent + ")"
        if value[:1] in ('"', "{", "("):
            return value
        return quote(value)

    lines = ["// !$*UTF8*$!", "{", "\tarchiveVersion = 1;", "\tclasses = {", "\t};", "\tobjectVersion = 56;", "\tobjects = {"]
    by_isa = {}
    for identifier, body in objects.items():
        by_isa.setdefault(body["isa"], []).append(identifier)
    for isa in sorted(by_isa):
        lines.append("")
        lines.append("/* Begin %s section */" % isa)
        for identifier in sorted(by_isa[isa]):
            body = dict(objects[identifier])
            isa_value = body.pop("isa")
            rendered = render(dict(body, isa=isa_value), 2)
            lines.append("\t\t%s = %s;" % (identifier, rendered))
        lines.append("/* End %s section */" % isa)
    lines += ["\t};", "\trootObject = %s;" % root, "}", ""]

    os.makedirs(PROJECT, exist_ok=True)
    with open(os.path.join(PROJECT, "project.pbxproj"), "w") as f:
        f.write("\n".join(lines))
    print("wrote %s (%d shared sources)" % (PROJECT, len(shared_sources())))


if __name__ == "__main__":
    main()
