import Darwin
import Foundation

@main
struct TestRunner {
    @MainActor
    static func main() {
        print("PomodoroCore 单元测试")
        print("")
        let result = PomodoroEngineTests().runAllTests()
        print("")
        if result.failed == 0 {
            print("全部通过：\(result.passed) 个测试")
        } else {
            print("通过 \(result.passed) 个，失败 \(result.failed) 个")
        }
        exit(result.failed == 0 ? 0 : 1)
    }
}
