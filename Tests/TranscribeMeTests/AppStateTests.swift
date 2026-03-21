import XCTest
@testable import TranscribeMe

final class AppStateTests: XCTestCase {
    func testInitialState() {
        let _ = AppState.shared
        // Note: AppState.shared is a singleton, so its state might be affected by other things
        // In a real app, we might want to make it non-singleton for tests or reset it
    }
    
    func testTransitionWithError() {
        let appState = AppState.shared
        let expectation = XCTestExpectation(description: "Transition to error")
        
        appState.transition(to: .error, message: "Something went wrong")
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            XCTAssertEqual(appState.status, .error)
            XCTAssertEqual(appState.errorMessage, "Something went wrong")
            expectation.fulfill()
        }
        
        wait(for: [expectation], timeout: 1.0)
    }
    
    func testTransitionClearsError() {
        let appState = AppState.shared
        appState.status = .error
        appState.errorMessage = "Old error"
        
        let expectation = XCTestExpectation(description: "Transition to idle clears error")
        
        appState.transition(to: .idle)
        
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            XCTAssertEqual(appState.status, .idle)
            XCTAssertNil(appState.errorMessage)
            expectation.fulfill()
        }
        
        wait(for: [expectation], timeout: 1.0)
    }
}
