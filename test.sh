#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
mkdir -p build
course_sources=(Sources/Observation.swift Sources/Verification.swift Sources/Lesson.swift Sources/Layout.swift Sources/Catalog.swift Sources/ProfitVerification.swift Sources/ProfitLesson.swift Sources/TextLesson.swift Sources/Recovery.swift Sources/ProgressSafety.swift Sources/Tutorial.swift Sources/FeatureStepEvidence.swift)
course_frameworks=(-framework AppKit -framework ApplicationServices -framework ScreenCaptureKit -framework Vision)
xcrun swiftc -swift-version 5 "${course_sources[@]}" Tests/main.swift Tests/FeatureCourses.swift -o build/coach-tests "${course_frameworks[@]}"
./build/coach-tests "$PWD"
xcrun swiftc -swift-version 5 Sources/ProductSupport.swift Tests/Setup/main.swift -o build/setup-tests -framework AppKit -framework ApplicationServices
./build/setup-tests "$PWD/Packaging/product.json"
python3 -m unittest discover -s Tests -p 'test_packaging.py'
xcrun swiftc -swift-version 5 Sources/Observation.swift Sources/WorkBuddyInterface.swift Tests/SetupInterface/main.swift -o build/interface-tests -framework AppKit -framework ApplicationServices -framework ScreenCaptureKit -framework Vision
./build/interface-tests
xcrun swiftc -swift-version 5 "${course_sources[@]}" Sources/WorkBuddyInterface.swift Sources/ProductSupport.swift Tests/ExploreFlows/main.swift -o build/explore-tests "${course_frameworks[@]}"
./build/explore-tests "$PWD"
xcrun swiftc -swift-version 5 "${course_sources[@]}" Tests/FirstCourse/main.swift -o build/first-course-tests "${course_frameworks[@]}"
./build/first-course-tests "$PWD"
xcrun swiftc -swift-version 5 "${course_sources[@]}" Sources/ProductSupport.swift Sources/CourseUpdater.swift Tests/CourseUpdater/main.swift -o build/course-updater-tests "${course_frameworks[@]}"
./build/course-updater-tests "$PWD"
