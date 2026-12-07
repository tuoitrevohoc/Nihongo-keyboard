#!/usr/bin/env python3
"""Writes Nihongo.xcodeproj without XcodeGen: the same targets, files and settings as
project.yml (keep the two in step). For machines where XcodeGen is not installed.

    python3 -I tools/make_xcodeproj.py
"""
import hashlib
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEAM = "264RB56734"
objects = {}


def uid(*parts):
    return hashlib.md5("/".join(parts).encode()).hexdigest()[:24].upper()


def q(value):
    text = str(value)
    if text and all(c.isalnum() or c in "._/$" for c in text) and not text.startswith("$("):
        return text
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def render(value, indent=2):
    pad = "\t" * indent
    if isinstance(value, dict):
        inner = "".join(f"{pad}\t{q(k)} = {render(v, indent + 1)};\n" for k, v in value.items())
        return "{\n" + inner + pad + "}"
    if isinstance(value, list):
        inner = "".join(f"{pad}\t{render(v, indent + 1)},\n" for v in value)
        return "(\n" + inner + pad + ")"
    return q(value)


FILE_TYPES = {".swift": "sourcecode.swift", ".json": "text.json", ".bin": "file", ".sqlite": "file",
              ".xcassets": "folder.assetcatalog", ".xcstrings": "text.json.xcstrings", ".plist": "text.plist.xml",
              ".entitlements": "text.plist.entitlements", ".storekit": "text", "": "text"}

file_refs = {}


def file_ref(path):
    if path in file_refs:
        return file_refs[path]
    ext = os.path.splitext(path)[1]
    ref = uid("file", path)
    objects[ref] = {"isa": "PBXFileReference", "lastKnownFileType": FILE_TYPES.get(ext, "file"),
                    "path": os.path.basename(path), "sourceTree": "<group>"}
    file_refs[path] = ref
    return ref


groups = {}


def group(path):
    """The group for a folder, made with its parents."""
    if path in groups:
        return groups[path]
    ref = uid("group", path)
    objects[ref] = {"isa": "PBXGroup", "children": [], "path": os.path.basename(path), "sourceTree": "<group>"}
    groups[path] = ref
    parent = group(os.path.dirname(path)) if os.path.dirname(path) else main_group
    objects[parent]["children"].append(ref)
    return ref


main_group = uid("main group")
objects[main_group] = {"isa": "PBXGroup", "children": [], "sourceTree": "<group>"}
products_group = uid("products")
objects[products_group] = {"isa": "PBXGroup", "children": [], "name": "Products", "sourceTree": "<group>"}
frameworks_group = uid("frameworks")
objects[frameworks_group] = {"isa": "PBXGroup", "children": [], "name": "Frameworks", "sourceTree": "<group>"}


def add_file(path):
    ref = file_ref(path)
    g = group(os.path.dirname(path))
    if ref not in objects[g]["children"]:
        objects[g]["children"].append(ref)
    return ref


def files_in(folder, exts=None, skip=()):
    out = []
    for dirpath, dirnames, filenames in os.walk(os.path.join(ROOT, folder)):
        dirnames[:] = sorted(d for d in dirnames if not d.endswith(".xcassets"))
        rel = os.path.relpath(dirpath, ROOT)
        for d in sorted(os.listdir(dirpath)):
            if d.endswith(".xcassets"):
                out.append(os.path.join(rel, d))
        for name in sorted(filenames):
            if name.startswith(".") or name in skip:
                continue
            if exts and os.path.splitext(name)[1] not in exts:
                continue
            out.append(os.path.join(rel, name))
    return out


sqlite_ref = uid("libsqlite3")
objects[sqlite_ref] = {"isa": "PBXFileReference", "lastKnownFileType": "sourcecode.text-based-dylib-definition",
                       "name": "libsqlite3.tbd", "path": "usr/lib/libsqlite3.tbd", "sourceTree": "SDKROOT"}
objects[frameworks_group]["children"].append(sqlite_ref)


def build_files(target, paths):
    out = []
    for path in paths:
        ref = file_ref(path) if path != "libsqlite3.tbd" else sqlite_ref
        if path != "libsqlite3.tbd":
            add_file(path)
        bf = uid("build", target, path)
        objects[bf] = {"isa": "PBXBuildFile", "fileRef": ref}
        out.append(bf)
    return out


def phase(isa, target, key, files, **extra):
    ref = uid("phase", target, key)
    objects[ref] = {"isa": isa, "buildActionMask": 2147483647, "files": files,
                    "runOnlyForDeploymentPostprocessing": 0, **extra}
    return ref


def config_list(owner, debug, release):
    refs = []
    for name, settings in (("Debug", debug), ("Release", release)):
        ref = uid("config", owner, name)
        objects[ref] = {"isa": "XCBuildConfiguration", "buildSettings": settings, "name": name}
        refs.append(ref)
    ref = uid("configlist", owner)
    objects[ref] = {"isa": "XCConfigurationList", "buildConfigurations": refs,
                    "defaultConfigurationIsVisible": 0, "defaultConfigurationName": "Release"}
    return ref


COMMON = {"ALWAYS_SEARCH_USER_PATHS": "NO", "CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES",
          "CODE_SIGN_STYLE": "Automatic", "CURRENT_PROJECT_VERSION": "1", "DEVELOPMENT_TEAM": TEAM,
          "ENABLE_STRICT_OBJC_MSGSEND": "YES", "GCC_C_LANGUAGE_STANDARD": "gnu11", "IPHONEOS_DEPLOYMENT_TARGET": "16.0",
          "MARKETING_VERSION": "1.0.0", "SDKROOT": "iphoneos", "SWIFT_EMIT_LOC_STRINGS": "NO", "SWIFT_VERSION": "5.0",
          "TARGETED_DEVICE_FAMILY": "1,2", "LOCALIZATION_PREFERS_STRING_CATALOGS": "YES"}
DEBUG = {**COMMON, "DEBUG_INFORMATION_FORMAT": "dwarf", "ENABLE_TESTABILITY": "YES", "GCC_OPTIMIZATION_LEVEL": "0",
         "GCC_PREPROCESSOR_DEFINITIONS": ["DEBUG=1", "$(inherited)"], "ONLY_ACTIVE_ARCH": "YES",
         "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG", "SWIFT_OPTIMIZATION_LEVEL": "-Onone"}
RELEASE = {**COMMON, "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym", "SWIFT_COMPILATION_MODE": "wholemodule",
           "SWIFT_OPTIMIZATION_LEVEL": "-O", "VALIDATE_PRODUCT": "YES"}


def target_settings(extra):
    base = {"LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"], **extra}
    return base, dict(base)


targets = {}


def native_target(name, product_type, product_name, ext, phases, settings, dependencies=()):
    product = uid("product", name)
    objects[product] = {"isa": "PBXFileReference", "explicitFileType": ext, "includeInIndex": 0,
                        "path": product_name, "sourceTree": "BUILT_PRODUCTS_DIR"}
    objects[products_group]["children"].append(product)
    debug, release = target_settings(settings)
    ref = uid("target", name)
    objects[ref] = {"isa": "PBXNativeTarget", "buildConfigurationList": config_list(name, debug, release),
                    "buildPhases": phases, "buildRules": [], "dependencies": list(dependencies), "name": name,
                    "productName": name, "productReference": product, "productType": product_type}
    targets[name] = (ref, product)
    return ref


def dependency(on, project):
    proxy = uid("proxy", on)
    objects[proxy] = {"isa": "PBXContainerItemProxy", "containerPortal": project, "proxyType": 1,
                      "remoteGlobalIDString": targets[on][0], "remoteInfo": on}
    dep = uid("dependency", on)
    objects[dep] = {"isa": "PBXTargetDependency", "target": targets[on][0], "targetProxy": proxy}
    return dep


project = uid("project")
shared = files_in("Shared", {".swift", ".xcstrings"})
shared_sources = [p for p in shared if p.endswith(".swift")]
strings = [p for p in shared if p.endswith(".xcstrings")]

# Keyboard extension.
kb = "NihongoKeyboard"
kb_sources = files_in("Keyboard", {".swift"}) + shared_sources
kb_resources = strings + ["data/handwriting.bin", "data/grammar.json", "Generated/Nihongo.sqlite", "Generated/connection.bin"]
for path in ["Keyboard/Info.plist", "Keyboard/NihongoKeyboard.entitlements"]:
    add_file(path)
native_target(kb, "com.apple.product-type.app-extension", "NihongoKeyboard.appex", "wrapper.app-extension", [
    phase("PBXShellScriptBuildPhase", kb, "Build dictionary", [], name="Build dictionary",
          inputPaths=["$(PROJECT_DIR)/data/meanings/en.tsv", "$(PROJECT_DIR)/data/bigrams.tsv", "$(PROJECT_DIR)/scripts/build-db.py"],
          outputPaths=["$(PROJECT_DIR)/Generated/Nihongo.sqlite", "$(PROJECT_DIR)/Generated/connection.bin"],
          shellPath="/bin/sh",
          shellScript='python3 "$PROJECT_DIR/scripts/build-db.py" "$PROJECT_DIR/Generated/Nihongo.sqlite" --if-stale\n'),
    phase("PBXSourcesBuildPhase", kb, "Sources", build_files(kb, kb_sources)),
    phase("PBXResourcesBuildPhase", kb, "Resources", build_files(kb, kb_resources)),
    phase("PBXFrameworksBuildPhase", kb, "Frameworks", build_files(kb, ["libsqlite3.tbd"])),
], {"PRODUCT_BUNDLE_IDENTIFIER": "com.banhtieu.nihongo.keyboard", "INFOPLIST_FILE": "Keyboard/Info.plist",
    "CODE_SIGN_ENTITLEMENTS": "Keyboard/NihongoKeyboard.entitlements", "APPLICATION_EXTENSION_API_ONLY": "YES",
    "ENABLE_USER_SCRIPT_SANDBOXING": "NO", "PRODUCT_NAME": "$(TARGET_NAME)", "SKIP_INSTALL": "YES",
    "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks", "@executable_path/../../Frameworks"]})

# The app.
app = "Nihongo"
app_files = [p for p in files_in("App") if p.endswith((".swift", ".xcassets"))]
app_sources = [p for p in app_files if p.endswith(".swift")] + shared_sources
app_resources = [p for p in app_files if p.endswith(".xcassets")] + strings + [
    "data/jlpt/jlpt-grammar.json", "licenses/LICENSE.jmdict", "licenses/LICENSE.mozc",
    "licenses/LICENSE.kanjivg", "licenses/LICENSE.tatoeba"]
for path in ["App/Info.plist", "App/Nihongo.entitlements", "StoreKit/Nihongo.storekit"]:
    add_file(path)
embed_file = uid("build", app, "embed appex")
objects[embed_file] = {"isa": "PBXBuildFile", "fileRef": targets[kb][1],
                       "settings": {"ATTRIBUTES": ["RemoveHeadersOnCopy"]}}
native_target(app, "com.apple.product-type.application", "Nihongo.app", "wrapper.application", [
    phase("PBXSourcesBuildPhase", app, "Sources", build_files(app, app_sources)),
    phase("PBXResourcesBuildPhase", app, "Resources", build_files(app, app_resources)),
    phase("PBXFrameworksBuildPhase", app, "Frameworks", build_files(app, ["libsqlite3.tbd"])),
    phase("PBXCopyFilesBuildPhase", app, "Embed App Extensions", [embed_file], dstPath="", dstSubfolderSpec=13,
          name="Embed Foundation Extensions"),
], {"PRODUCT_BUNDLE_IDENTIFIER": "com.banhtieu.nihongo", "INFOPLIST_FILE": "App/Info.plist",
    "CODE_SIGN_ENTITLEMENTS": "App/Nihongo.entitlements", "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
    "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor", "PRODUCT_NAME": "$(TARGET_NAME)"},
    dependencies=[dependency(kb, project)])

# Tests.
tests = "NihongoTests"
native_target(tests, "com.apple.product-type.bundle.unit-test", "NihongoTests.xctest", "wrapper.cfbundle", [
    phase("PBXSourcesBuildPhase", tests, "Sources", build_files(tests, files_in("Tests", {".swift"}))),
    phase("PBXResourcesBuildPhase", tests, "Resources", build_files(tests, ["StoreKit/Nihongo.storekit"])),
], {"PRODUCT_BUNDLE_IDENTIFIER": "com.banhtieu.nihongo.tests", "GENERATE_INFOPLIST_FILE": "YES",
    "BUNDLE_LOADER": "$(TEST_HOST)", "TEST_HOST": "$(BUILT_PRODUCTS_DIR)/Nihongo.app/$(BUNDLE_EXECUTABLE_FOLDER_PATH)/Nihongo",
    "PRODUCT_NAME": "$(TARGET_NAME)"}, dependencies=[dependency(app, project)])

for extra in ("README.md", "project.yml"):
    add_file(extra)
objects[main_group]["children"] += [frameworks_group, products_group]
objects[project] = {"isa": "PBXProject", "attributes": {"BuildIndependentTargetsInParallel": "YES",
                                                         "LastUpgradeCheck": 1600, "ORGANIZATIONNAME": "banhtieu"},
                    "buildConfigurationList": config_list("project", DEBUG, RELEASE), "compatibilityVersion": "Xcode 14.0",
                    "developmentRegion": "en", "hasScannedForEncodings": 0,
                    "knownRegions": ["en", "Base", "vi", "ko", "zh-Hans", "th", "id", "es", "fr", "de", "ru", "pt-BR"],
                    "mainGroup": main_group, "productRefGroup": products_group, "projectDirPath": "", "projectRoot": "",
                    "targets": [targets[app][0], targets[kb][0], targets[tests][0]]}

body = "// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {\n\t};\n\tobjectVersion = 56;\n\tobjects = {\n"
for ref in sorted(objects):
    body += f"\t\t{ref} = {render(objects[ref], 2)};\n"
body += f"\t}};\n\trootObject = {project};\n}}\n"
folder = os.path.join(ROOT, "Nihongo.xcodeproj")
os.makedirs(os.path.join(folder, "xcshareddata", "xcschemes"), exist_ok=True)
with open(os.path.join(folder, "project.pbxproj"), "w") as out:
    out.write(body)

scheme = f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1600" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{targets[app][0]}" BuildableName = "Nihongo.app" BlueprintName = "Nihongo" ReferencedContainer = "container:Nihongo.xcodeproj"/>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference skipped = "NO">
            <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{targets[tests][0]}" BuildableName = "NihongoTests.xctest" BlueprintName = "NihongoTests" ReferencedContainer = "container:Nihongo.xcodeproj"/>
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" debugServiceExtension = "internal" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{targets[app][0]}" BuildableName = "Nihongo.app" BlueprintName = "Nihongo" ReferencedContainer = "container:Nihongo.xcodeproj"/>
      </BuildableProductRunnable>
      <StoreKitConfigurationFileReference identifier = "../../StoreKit/Nihongo.storekit"/>
   </LaunchAction>
   <ProfileAction buildConfiguration = "Release" shouldUseLaunchSchemeArgsEnv = "YES" savedToolIdentifier = "" useCustomWorkingDirectory = "NO" debugDocumentVersioning = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         <BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{targets[app][0]}" BuildableName = "Nihongo.app" BlueprintName = "Nihongo" ReferencedContainer = "container:Nihongo.xcodeproj"/>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction buildConfiguration = "Debug"/>
   <ArchiveAction buildConfiguration = "Release" revealArchiveInOrganizer = "YES"/>
</Scheme>
'''
with open(os.path.join(folder, "xcshareddata", "xcschemes", "Nihongo.xcscheme"), "w") as out:
    out.write(scheme)
print("wrote Nihongo.xcodeproj:", len(objects), "objects")
