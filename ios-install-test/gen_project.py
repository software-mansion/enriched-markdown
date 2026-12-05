#!/usr/bin/env python3
"""Writes a minimal Xcode 16 iOS app project, as File > New > App makes it:
one app target whose sources are a synchronized folder, plus the
enriched-markdown-ios package added as a local package dependency.

usage: gen_project.py <dir> <name> <bundle-id> <package-path> [--scenes]
"""
import os, sys, hashlib

out, name, bundle, package = sys.argv[1:5]
scenes = '--scenes' in sys.argv
products = ['EnrichedMarkdown', 'EnrichedMarkdownLaTeX', 'EnrichedMarkdownSyntaxHighlighting']

def oid(key):
    return hashlib.md5((name + key).encode()).hexdigest()[:24].upper()

P = {k: oid(k) for k in ['project', 'main', 'products', 'app', 'target', 'src', 'sources', 'frameworks',
                         'resources', 'pkg', 'pcl', 'tcl', 'pdebug', 'prelease', 'tdebug', 'trelease']}
for p in products:
    P['dep' + p] = oid('dep' + p)
    P['bf' + p] = oid('bf' + p)

common = '''ALWAYS_SEARCH_USER_PATHS = NO;
\t\t\t\tCLANG_ENABLE_MODULES = YES;
\t\t\t\tCLANG_ENABLE_OBJC_ARC = YES;
\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 16.0;
\t\t\t\tSDKROOT = iphoneos;
\t\t\t\tSWIFT_VERSION = 5.0;'''
target = f'''CODE_SIGN_STYLE = Automatic;
\t\t\t\tCODE_SIGNING_ALLOWED = NO;
\t\t\t\tCURRENT_PROJECT_VERSION = 1;
\t\t\t\tGENERATE_INFOPLIST_FILE = YES;
\t\t\t\tINFOPLIST_KEY_UILaunchScreen_Generation = YES;
\t\t\t\tINFOPLIST_KEY_UIApplicationSceneManifest_Generation = {"YES" if scenes else "NO"};
\t\t\t\tINFOPLIST_KEY_UISupportedInterfaceOrientations = "UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight";
\t\t\t\tLD_RUNPATH_SEARCH_PATHS = ("$(inherited)", "@executable_path/Frameworks");
\t\t\t\tMARKETING_VERSION = 1.0;
\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = {bundle};
\t\t\t\tPRODUCT_NAME = "$(TARGET_NAME)";
\t\t\t\tTARGETED_DEVICE_FAMILY = 1;'''

def config(id_, settings, cfg):
    extra = '\n\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = "-Onone";\n\t\t\t\tDEBUG_INFORMATION_FORMAT = dwarf;' if cfg == 'Debug' else ''
    return f'''\t\t{id_} = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
\t\t\t\t{settings}{extra}
\t\t\t}};
\t\t\tname = {cfg};
\t\t}};'''

deps = '\n'.join(f'''\t\t{P['dep'+p]} = {{
\t\t\tisa = XCSwiftPackageProductDependency;
\t\t\tpackage = {P['pkg']};
\t\t\tproductName = {p};
\t\t}};''' for p in products)
buildfiles = '\n'.join(f'''\t\t{P['bf'+p]} = {{isa = PBXBuildFile; productRef = {P['dep'+p]}; }};''' for p in products)

pbx = f'''// !$*UTF8*$!
{{
\tarchiveVersion = 1;
\tclasses = {{
\t}};
\tobjectVersion = 77;
\tobjects = {{

/* Begin PBXBuildFile section */
{buildfiles}
/* End PBXBuildFile section */

\t\t{P['app']} = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = {name}.app; sourceTree = BUILT_PRODUCTS_DIR; }};
\t\t{P['src']} = {{isa = PBXFileSystemSynchronizedRootGroup; path = {name}; sourceTree = "<group>"; }};
\t\t{P['frameworks']} = {{
\t\t\tisa = PBXFrameworksBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = ({", ".join(P['bf'+p] for p in products)});
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
\t\t{P['main']} = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = ({P['src']}, {P['products']});
\t\t\tsourceTree = "<group>";
\t\t}};
\t\t{P['products']} = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = ({P['app']});
\t\t\tname = Products;
\t\t\tsourceTree = "<group>";
\t\t}};
\t\t{P['target']} = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {P['tcl']};
\t\t\tbuildPhases = ({P['sources']}, {P['frameworks']}, {P['resources']});
\t\t\tbuildRules = ();
\t\t\tdependencies = ();
\t\t\tfileSystemSynchronizedGroups = ({P['src']});
\t\t\tname = {name};
\t\t\tpackageProductDependencies = ({", ".join(P['dep'+p] for p in products)});
\t\t\tproductName = {name};
\t\t\tproductReference = {P['app']};
\t\t\tproductType = "com.apple.product-type.application";
\t\t}};
\t\t{P['project']} = {{
\t\t\tisa = PBXProject;
\t\t\tattributes = {{
\t\t\t\tBuildIndependentTargetsInParallel = 1;
\t\t\t\tLastSwiftUpdateCheck = 2620;
\t\t\t\tLastUpgradeCheck = 2620;
\t\t\t}};
\t\t\tbuildConfigurationList = {P['pcl']};
\t\t\tdevelopmentRegion = en;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (en, Base);
\t\t\tmainGroup = {P['main']};
\t\t\tminimizedProjectReferenceProxies = 1;
\t\t\tpackageReferences = ({P['pkg']});
\t\t\tpreferredProjectObjectVersion = 77;
\t\t\tproductRefGroup = {P['products']};
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = ({P['target']});
\t\t}};
\t\t{P['resources']} = {{
\t\t\tisa = PBXResourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = ();
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
\t\t{P['sources']} = {{
\t\t\tisa = PBXSourcesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = ();
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
{config(P['pdebug'], common, 'Debug')}
{config(P['prelease'], common, 'Release')}
{config(P['tdebug'], target, 'Debug')}
{config(P['trelease'], target, 'Release')}
\t\t{P['pcl']} = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = ({P['pdebug']}, {P['prelease']});
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};
\t\t{P['tcl']} = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = ({P['tdebug']}, {P['trelease']});
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t}};
\t\t{P['pkg']} = {{
\t\t\tisa = XCLocalSwiftPackageReference;
\t\t\trelativePath = "{package}";
\t\t}};
{deps}
\t}};
\trootObject = {P['project']};
}}
'''
proj = os.path.join(out, f'{name}.xcodeproj')
os.makedirs(proj, exist_ok=True)
open(os.path.join(proj, 'project.pbxproj'), 'w').write(pbx)
os.makedirs(os.path.join(out, name), exist_ok=True)
print(proj)
