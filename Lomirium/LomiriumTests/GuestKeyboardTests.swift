// SPDX-License-Identifier: GPL-2.0-or-later

import UIKit
import XCTest
@testable import Lomirium

@MainActor
final class GuestKeyboardTests: XCTestCase {
    func testKeyboardRequestBeforeWindowAttachmentTakesFocusWhenShown() throws {
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first { $0.isKeyWindow })
        let view = TextGuestMetalView(frame: CGRect(x: 0, y: 0, width: 100, height: 100), device: nil)
        defer {
            view.setKeyboardVisible(false)
            view.removeFromSuperview()
        }
        view.setKeyboardVisible(true)
        XCTAssertFalse(view.isFirstResponder)
        window.addSubview(view)
        XCTAssertTrue(view.isFirstResponder)
        view.setKeyboardVisible(false)
        XCTAssertFalse(view.isFirstResponder)
    }

    func testKeyboardFocusReturnsWhenGuestScreenReappears() throws {
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first { $0.isKeyWindow })
        let view = TextGuestMetalView(frame: CGRect(x: 0, y: 0, width: 100, height: 100), device: nil)
        let controller = GuestDisplayViewController(metalView: view)
        controller.loadViewIfNeeded()
        defer {
            view.setKeyboardVisible(false)
            view.removeFromSuperview()
        }
        window.addSubview(view)
        view.setKeyboardVisible(true)
        XCTAssertTrue(view.isFirstResponder)
        view.resignFirstResponder()
        XCTAssertFalse(view.isFirstResponder)
        controller.viewDidAppear(false)
        XCTAssertTrue(view.isFirstResponder)
    }

    func testCancelledKeyboardRequestDoesNotFocusAfterAttachment() throws {
        let window = try XCTUnwrap(UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first { $0.isKeyWindow })
        let view = TextGuestMetalView(frame: CGRect(x: 0, y: 0, width: 100, height: 100), device: nil)
        defer { view.removeFromSuperview() }
        view.setKeyboardVisible(true)
        view.setKeyboardVisible(false)
        window.addSubview(view)
        XCTAssertFalse(view.isFirstResponder)
    }
}
