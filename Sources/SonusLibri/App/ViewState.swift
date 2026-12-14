import SwiftUI
import AudiobookCore
import PlatformMac

/// The macOS 27 SDK declares `@State` as a macro whose plugin ships only with Xcode.
/// Referring to the property-wrapper type through an alias builds with the Command Line
/// Tools too, and behaves exactly like `@State`.
typealias ViewState<Value> = SwiftUI.State<Value>
