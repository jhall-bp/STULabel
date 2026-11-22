# This justfile validates the package and its real Xcode and SwiftPM consumers.

set shell := ["zsh", "-cu"]

build_dir := "build"
package_derived_data_dir := build_dir / "package"
demo_derived_data_dir := build_dir / "demo"
consumer_derived_data_dir := build_dir / "consumer"
package_scheme := "STULabel-Package"
demo_project := "Demo/STULabel.xcodeproj"
demo_scheme := "Demo"
consumer_workspace := "Integration/PackageConsumer/.swiftpm/xcode/package.xcworkspace"
consumer_scheme := "STULabelConsumer"
unicode_version := "17.0.0"
# Snapshot references use the iOS 27.0 font rasterizer; keep this runtime explicit.
simulator_destination := env("SIMULATOR_DESTINATION", "platform=iOS Simulator,OS=27.0,name=iPhone 17")
package_command := "xcodebuild -scheme " + package_scheme + " -derivedDataPath " + package_derived_data_dir
package_xcodebuild := package_command + " -quiet"
demo_xcodebuild := "xcodebuild -project " + demo_project + " -scheme " + demo_scheme + " -quiet -derivedDataPath " + demo_derived_data_dir
consumer_xcodebuild := "xcodebuild -workspace " + consumer_workspace + " -scheme " + consumer_scheme + " -quiet -derivedDataPath " + consumer_derived_data_dir
xcode_build_settings := "CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=NO"
lto_flags := if env_var_or_default("LTO", "") == "" { "" } else { "LLVM_LTO=" + env_var_or_default("LTO", "") }

# List available recipes.
default:
    @just --list

[arg("check", long="check", value="true")]
format check="false":
    #!/bin/bash

    roots=(Source Tests Demo/Demo Integration/PackageConsumer/Sources)
    if [[ "{{check}}" == "true" ]]; then
        swift_args=(lint --strict)
        clang_args=(--dry-run --Werror)
    else
        swift_args=(--in-place)
        clang_args=(-i)
    fi

    swift format "${swift_args[@]}" --recursive Package.swift Integration/PackageConsumer/Package.swift "${roots[@]}"
    swift_status=$?
    find "${roots[@]}" -type f \( -name '*.h' -o -name '*.hpp' -o -name '*.m' -o -name '*.mm' -o -name '*.c' -o -name '*.cc' -o -name '*.cpp' \) \
        -exec xcrun clang-format "${clang_args[@]}" {} +
    (( $? == 0 && swift_status == 0 ))

# Print the resolved Swift package manifest.
package-graph:
    swift package dump-package

# Resolve dependencies declared by the Swift package.
resolve:
    swift package resolve

# Validate the package and every supported consumer shape.
build: resolve build-package build-demo build-maccatalyst build-consumer

# Build both package products in debug and release configurations.
build-package: build-package-debug build-package-release

build-package-debug:
    {{ package_xcodebuild }} -configuration Debug -sdk iphoneos -destination 'generic/platform=iOS' build {{ xcode_build_settings }} {{ lto_flags }}
    {{ package_xcodebuild }} -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' build {{ xcode_build_settings }} {{ lto_flags }}

build-package-release:
    {{ package_xcodebuild }} -configuration Release -sdk iphoneos -destination 'generic/platform=iOS' build {{ xcode_build_settings }} {{ lto_flags }}
    {{ package_xcodebuild }} -configuration Release -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' build {{ xcode_build_settings }} {{ lto_flags }}

# Build the app that exercises the package from Swift and Objective-C.
build-demo:
    {{ demo_xcodebuild }} -configuration Debug -destination 'generic/platform=iOS Simulator' build {{ xcode_build_settings }} {{ lto_flags }}

# Build the Demo through its supported Mac Catalyst destination.
build-maccatalyst:
    {{ demo_xcodebuild }} -configuration Debug -destination 'generic/platform=macOS,variant=Mac Catalyst' build {{ xcode_build_settings }} {{ lto_flags }}

# Build a separate package that consumes STULabel exclusively through its public products.
build-consumer:
    {{ consumer_xcodebuild }} -configuration Debug -destination 'generic/platform=iOS Simulator' build {{ xcode_build_settings }} {{ lto_flags }}

# Build the complete package test suite for the iOS simulator.
build-for-testing: resolve
    {{ package_xcodebuild }} -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' build-for-testing {{ xcode_build_settings }} {{ lto_flags }}

# Run every SwiftPM test target: Swift, Objective-C ARC, and Objective-C no-ARC.
test: build-for-testing
    {{ package_xcodebuild }} -configuration Debug -destination '{{ simulator_destination }}' test-without-building -only-testing:STULabelTests -only-testing:STULabelTestsObjC -only-testing:STULabelTestsObjCNoARC {{ xcode_build_settings }} {{ lto_flags }}

# Run the complete suite except the two longest tests, for local iteration only.
test-fast: build-for-testing
    {{ package_xcodebuild }} -configuration Debug -destination '{{ simulator_destination }}' test-without-building -only-testing:STULabelTests -only-testing:STULabelTestsObjC -only-testing:STULabelTestsObjCNoARC -skip-testing:STULabelTestsObjC/NSStringRefTests/testUnicode17GraphemeClusterBreakFinding '-skip-testing:STULabelTests/ShapedStringTests/`CTTypesetter thread safety`()' {{ xcode_build_settings }} {{ lto_flags }}

# Run a single opt-in Release benchmark. Pass its suite and test method.
benchmark test_id:
    TEST_RUNNER_STU_LAYOUT_BENCHMARKS=1 {{ package_command }} -configuration Release -destination '{{ simulator_destination }}' -parallel-testing-enabled NO -enableCodeCoverage NO '-only-testing:STULabelTests/{{ test_id }}' test {{ xcode_build_settings }} {{ lto_flags }}

# Remove Xcode build products and test results.
clean:
    {{ package_xcodebuild }} clean {{ xcode_build_settings }} {{ lto_flags }}
    {{ demo_xcodebuild }} clean {{ xcode_build_settings }} {{ lto_flags }}
    {{ consumer_xcodebuild }} clean {{ xcode_build_settings }} {{ lto_flags }}

generate-unicode-code-point-properties:
    uv run Scripts/generate_unicode_code_point_properties.py \
          --unicode-version {{ unicode_version }} \
          --verify-tail \
          --output Source/STULabel/Internal/UnicodeCodePointProperties.generated.inc \
          --test-fixtures-dir Tests/STULabelTestsObjC/Internal
