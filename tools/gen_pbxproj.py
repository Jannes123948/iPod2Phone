import sys, os

root = sys.argv[1]
srcs = ["AppDelegate", "Settings", "Theme", "Icons", "Player", "Library", "StatusBarView", "ClickWheelView",
        "MenuScreen", "NowPlayingScreen", "ArtworkSlideshowView", "Menus", "IPodViewController", "Screen", "CoverFlowScreen",
        "Localization", "Extras", "Playlists", "Lyrics", "Holo", "Radio", "Nano", "PiRadio", "Weather", "Weltradio"]


def fid(n): return "A1F0000000000000000%05d" % n
def bid(n): return "A1B0000000000000000%05d" % n


files = []
for i, s in enumerate(srcs):
    files.append((fid(i + 1), bid(i + 1), s + ".swift", "sourcecode.swift", "src"))
files.append((fid(50), bid(50), "LaunchScreen.storyboard", "file.storyboard", "res"))
files.append((fid(51), bid(51), "Assets.xcassets", "folder.assetcatalog", "res"))
INFO = fid(60); PRODUCT = fid(70)
G_MAIN = "A1C000000000000000000001"; G_APP = "A1C000000000000000000002"; G_PRODUCTS = "A1C000000000000000000003"
PROJECT = "A1D000000000000000000001"; TARGET = "A1D000000000000000000002"
P_SRC = "A1E000000000000000000001"; P_RES = "A1E000000000000000000002"; P_FW = "A1E000000000000000000003"
CL_PROJ = "A1E000000000000000000010"; CL_TGT = "A1E000000000000000000011"
C_PD = "A1E000000000000000000020"; C_PR = "A1E000000000000000000021"
C_TD = "A1E000000000000000000022"; C_TR = "A1E000000000000000000023"

T = "\t"
o = []
o.append("// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {\n\t};\n\tobjectVersion = 54;\n\tobjects = {\n")
o.append("\n/* Begin PBXBuildFile section */\n")
for f, b, n, t, ph in files:
    o.append(f"\t\t{b} /* {n} in {'Sources' if ph == 'src' else 'Resources'} */ = {{isa = PBXBuildFile; fileRef = {f} /* {n} */; }};\n")
o.append("/* End PBXBuildFile section */\n\n/* Begin PBXFileReference section */\n")
for f, b, n, t, ph in files:
    o.append(f"\t\t{f} /* {n} */ = {{isa = PBXFileReference; lastKnownFileType = {t}; path = {n}; sourceTree = \"<group>\"; }};\n")
o.append(f"\t\t{INFO} /* Info.plist */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = Info.plist; sourceTree = \"<group>\"; }};\n")
o.append(f"\t\t{PRODUCT} /* iPod2Phone.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = iPod2Phone.app; sourceTree = BUILT_PRODUCTS_DIR; }};\n")
o.append("/* End PBXFileReference section */\n\n/* Begin PBXFrameworksBuildPhase section */\n")
o.append(f"\t\t{P_FW} /* Frameworks */ = {{\n\t\t\tisa = PBXFrameworksBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n")
o.append("/* End PBXFrameworksBuildPhase section */\n\n/* Begin PBXGroup section */\n")
o.append(f"\t\t{G_MAIN} = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n\t\t\t\t{G_APP} /* iPod2Phone */,\n\t\t\t\t{G_PRODUCTS} /* Products */,\n\t\t\t);\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
ch = "".join(f"\t\t\t\t{f} /* {n} */,\n" for f, b, n, t, ph in files)
o.append(f"\t\t{G_APP} /* iPod2Phone */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n{ch}\t\t\t\t{INFO} /* Info.plist */,\n\t\t\t);\n\t\t\tpath = iPod2Phone;\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
o.append(f"\t\t{G_PRODUCTS} /* Products */ = {{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (\n\t\t\t\t{PRODUCT} /* iPod2Phone.app */,\n\t\t\t);\n\t\t\tname = Products;\n\t\t\tsourceTree = \"<group>\";\n\t\t}};\n")
o.append("/* End PBXGroup section */\n\n/* Begin PBXNativeTarget section */\n")
o.append(f"""\t\t{TARGET} /* iPod2Phone */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {CL_TGT} /* Build configuration list for PBXNativeTarget "iPod2Phone" */;
\t\t\tbuildPhases = (
\t\t\t\t{P_SRC} /* Sources */,
\t\t\t\t{P_FW} /* Frameworks */,
\t\t\t\t{P_RES} /* Resources */,
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\t\t\t);
\t\t\tname = iPod2Phone;
\t\t\tproductName = iPod2Phone;
\t\t\tproductReference = {PRODUCT} /* iPod2Phone.app */;
\t\t\tproductType = "com.apple.product-type.application";
\t\t}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
\t\t{PROJECT} /* Project object */ = {{
\t\t\tisa = PBXProject;
\t\t\tattributes = {{
\t\t\t\tLastSwiftUpdateCheck = 1500;
\t\t\t\tLastUpgradeCheck = 1500;
\t\t\t\tTargetAttributes = {{
\t\t\t\t\t{TARGET} = {{
\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;
\t\t\t\t\t}};
\t\t\t\t}};
\t\t\t}};
\t\t\tbuildConfigurationList = {CL_PROJ} /* Build configuration list for PBXProject "iPod2Phone" */;
\t\t\tcompatibilityVersion = "Xcode 12.0";
\t\t\tdevelopmentRegion = de;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (
\t\t\t\ten,
\t\t\t\tde,
\t\t\t\tBase,
\t\t\t);
\t\t\tmainGroup = {G_MAIN};
\t\t\tproductRefGroup = {G_PRODUCTS} /* Products */;
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
\t\t\t\t{TARGET} /* iPod2Phone */,
\t\t\t);
\t\t}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
\t\t{P_RES} /* Resources */ = {{
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
""")
for f, b, n, t, ph in files:
    if ph == "res":
        o.append(f"\t\t\t\t{b} /* {n} in Resources */,\n")
o.append(f"\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}};\n/* End PBXResourcesBuildPhase section */\n\n/* Begin PBXSourcesBuildPhase section */\n\t\t{P_SRC} /* Sources */ = {{\n\t\t\tisa = PBXSourcesBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n")
for f, b, n, t, ph in files:
    if ph == "src":
        o.append(f"\t\t\t\t{b} /* {n} in Sources */,\n")
o.append("\t\t\t);\n\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t};\n/* End PBXSourcesBuildPhase section */\n\n/* Begin XCBuildConfiguration section */\n")


def conf(id_, name, settings):
    body = "".join(f"\t\t\t\t{k} = {v};\n" for k, v in sorted(settings))
    return f"\t\t{id_} /* {name} */ = {{\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {{\n{body}\t\t\t}};\n\t\t\tname = {name};\n\t\t}};\n"


common = [("ALWAYS_SEARCH_USER_PATHS", "NO"), ("CLANG_ENABLE_MODULES", "YES"), ("CLANG_ENABLE_OBJC_ARC", "YES"),
          ("ENABLE_BITCODE", "NO"), ("ENABLE_STRICT_OBJC_MSGSEND", "YES"), ("GCC_C_LANGUAGE_STANDARD", "gnu11"),
          ("IPHONEOS_DEPLOYMENT_TARGET", "12.0"), ("SDKROOT", "iphoneos"), ("SWIFT_VERSION", "5.0")]
o.append(conf(C_PD, "Debug", common + [("DEBUG_INFORMATION_FORMAT", "dwarf"), ("ENABLE_TESTABILITY", "YES"),
                                       ("GCC_OPTIMIZATION_LEVEL", "0"), ("ONLY_ACTIVE_ARCH", "YES"),
                                       ("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "DEBUG"),
                                       ("SWIFT_OPTIMIZATION_LEVEL", '"-Onone"')]))
o.append(conf(C_PR, "Release", common + [("DEBUG_INFORMATION_FORMAT", '"dwarf-with-dsym"'), ("ENABLE_NS_ASSERTIONS", "NO"),
                                         ("SWIFT_COMPILATION_MODE", "wholemodule"), ("SWIFT_OPTIMIZATION_LEVEL", '"-O"'),
                                         ("VALIDATE_PRODUCT", "YES")]))
tgt = [("ASSETCATALOG_COMPILER_APPICON_NAME", "AppIcon"), ("CODE_SIGN_STYLE", "Automatic"),
       ("CURRENT_PROJECT_VERSION", "22"), ("INFOPLIST_FILE", "iPod2Phone/Info.plist"),
       ("IPHONEOS_DEPLOYMENT_TARGET", "12.0"), ("LD_RUNPATH_SEARCH_PATHS", '"$(inherited) @executable_path/Frameworks"'),
       ("MARKETING_VERSION", "0.1.4"), ("PRODUCT_BUNDLE_IDENTIFIER", "com.ipod2phone.app"),
       ("PRODUCT_NAME", '"$(TARGET_NAME)"'), ("SWIFT_VERSION", "5.0"), ("TARGETED_DEVICE_FAMILY", "1")]
o.append(conf(C_TD, "Debug", tgt))
o.append(conf(C_TR, "Release", tgt))
o.append("/* End XCBuildConfiguration section */\n\n/* Begin XCConfigurationList section */\n")
for cl, name, d, r in [(CL_PROJ, 'PBXProject "iPod2Phone"', C_PD, C_PR), (CL_TGT, 'PBXNativeTarget "iPod2Phone"', C_TD, C_TR)]:
    o.append(f"\t\t{cl} /* Build configuration list for {name} */ = {{\n\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (\n\t\t\t\t{d} /* Debug */,\n\t\t\t\t{r} /* Release */,\n\t\t\t);\n\t\t\tdefaultConfigurationIsVisible = 0;\n\t\t\tdefaultConfigurationName = Release;\n\t\t}};\n")
o.append(f"/* End XCConfigurationList section */\n\t}};\n\trootObject = {PROJECT} /* Project object */;\n}}\n")

out = os.path.join(root, "iPod2Phone.xcodeproj")
os.makedirs(out, exist_ok=True)
with open(os.path.join(out, "project.pbxproj"), "w", newline="\n") as fh:
    fh.write("".join(o))
for f, b, n, t, ph in files:
    assert os.path.exists(os.path.join(root, "iPod2Phone", n)), n
print("ok", len(files), "files")
