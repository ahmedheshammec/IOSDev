//
//  ByteRaptorWidgetBundle.swift
//  ByteRaptorWidget
//
//  Created by Ahmed Hesham on 18/04/2026.
//

import WidgetKit
import SwiftUI

@main
struct ByteRaptorWidgetBundle: WidgetBundle {
    var body: some Widget {
        ByteRaptorWidget()
        ByteRaptorWidgetControl()
        ByteRaptorWidgetLiveActivity()
    }
}
