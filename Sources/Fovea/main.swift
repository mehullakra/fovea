import Foundation
let args = CommandLine.arguments
if args.contains("--selftest") { exit(SelfTest.run()) }
if args.contains("--calibrate") { SelfTest.calibrate(); exit(0) }
if args.contains("--playlists") { SelfTest.playlists(); exit(0) }
if let i = args.firstIndex(of: "--shots") { Shots.run(args[i + 1]); exit(0) }
if let i = args.firstIndex(of: "--demo") { Demo.run(args[i + 1]); exit(0) }
import AppKit
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
