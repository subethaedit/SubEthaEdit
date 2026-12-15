//  Cocoa.h (iOS shim)
//  SubEthaEdit-iOS
//
//  Several shared SubEthaEdit-Mac headers #import <Cocoa/Cocoa.h> but only need
//  Foundation. On iOS this shim stands in for it. AppKit-only classes that appear
//  in shared method declarations are forward-declared so the headers parse.

#import <UIKit/UIKit.h>

@class NSTextView, NSColor, NSImage, NSFont, NSWindow;
