//
//  CustomSlider.swift
//  MTMR
//
//  Created by Anton Palgunov on 15/04/2018.
//  Copyright © 2018 Anton Palgunov. All rights reserved.
//

import AppKit

class CustomSliderCell: NSSliderCell {
    /// Template knobs (the outline icons) are stored pre-tinted white: drawn as-is they are black and
    /// disappear on the black Touch Bar. Colour images are kept unchanged.
    var knobImage: NSImage! {
        didSet { knobImage = Self.touchBarKnob(knobImage) }
    }

    /// didSet does not run for assignments inside this class's own initializers, so init(knob:) calls this too.
    private static func touchBarKnob(_ image: NSImage?) -> NSImage? {
        guard let image = image, image.isTemplate else { return image }
        return IconLibrary.tinted(image, color: .white)
    }
    /// Styling from the preset (see SliderStyle). nil keeps the original look.
    var activeColor: NSColor?
    var trackColor: NSColor?
    var knobColor: NSColor?
    var barHeight: CGFloat?
    var isGlass = false
    private var _currentKnobRect: NSRect!
    private var _barRect: NSRect!

    required init(coder aDecoder: NSCoder) {
        super.init(coder: aDecoder)
    }

    override init() {
        super.init()
    }

    init(knob: NSImage?) {
        super.init()
        knobImage = Self.touchBarKnob(knob)
    }

    override func drawKnob(_ knobRect: NSRect) {
        if knobImage == nil {
            if let knobColor = knobColor {
                // Round knob, centred on the track.
                let height = controlView?.bounds.height ?? knobRect.height
                let side = max(min(height - 4, 14), 6)
                let x = min(max(knobRect.midX - side / 2, 0), (controlView?.bounds.width ?? knobRect.maxX) - side)
                let circle = NSRect(x: x, y: (height - side) / 2, width: side, height: side)
                if isGlass {
                    GlassPainter.drawKnob(in: circle, tint: knobColor)
                } else {
                    knobColor.setFill()
                    NSBezierPath(ovalIn: circle).fill()
                }
                return
            }
            super.drawKnob(knobRect)
            return
        }

        _currentKnobRect = knobRect
        drawBar(inside: _barRect, flipped: true)

        // A Touch Bar slider is only ~19 pt high (measured on an M1); a 24 pt icon drawn at its natural size
        // from y+3 was cut off at the bottom. Fit the knob to the control's height and centre it vertically;
        // the horizontal travel formula is unchanged, only it uses the drawn width.
        let height = controlView?.bounds.height ?? knobRect.height
        let side = min(knobImage.size.height, max(height - 2, 1))
        let width = knobImage.size.width * side / max(knobImage.size.height, 1)
        let x = (knobRect.origin.x * (_barRect.size.width - (width - knobRect.size.width)) / _barRect.size.width) + 1
        let y = (height - side) / 2

        // Clear the track under the knob so the white icon stays readable over the bright active part.
        let knobFrame = NSRect(x: x, y: y, width: width, height: side)
        NSColor.black.setFill()
        NSBezierPath(roundedRect: knobFrame.insetBy(dx: -2, dy: 0), xRadius: 4, yRadius: 4).fill()
        knobImage.draw(
            in: knobFrame,
            from: .zero,
            operation: .sourceOver,
            fraction: 1,
            respectFlipped: true,
            hints: nil
        )
    }

    override func drawBar(inside aRect: NSRect, flipped _: Bool) {
        _barRect = aRect

        let thickness = barHeight ?? CGFloat(4)
        // Fully rounded ends: the radius is half the thickness.
        let barRadius = thickness / 2

        var bgRect = aRect
        if barHeight != nil {
            bgRect.origin.y = aRect.midY - thickness / 2
        }
        bgRect.size.height = thickness

        // Inactive track (right of the knob) dark, active part (the value) bright, like the system sliders'
        // filled track; it used to be the other way round.
        let bg = NSBezierPath(roundedRect: bgRect, xRadius: barRadius, yRadius: barRadius)
        (trackColor ?? NSColor(white: 0.3, alpha: 1)).setFill()
        bg.fill()
        if isGlass {
            NSColor(white: 1, alpha: 0.35).setStroke()
            bg.lineWidth = 0.5
            bg.stroke()
        }

        var activeRect = bgRect

        activeRect.size.width = CGFloat((Double(bgRect.size.width) / (maxValue - minValue)) * doubleValue)
        if isGlass, activeRect.width > 0 {
            GlassPainter.drawPill(in: activeRect, tint: activeColor ?? NSColor(white: 0.85, alpha: 1))
        } else {
            let active = NSBezierPath(roundedRect: activeRect, xRadius: barRadius, yRadius: barRadius)
            (activeColor ?? NSColor(white: 0.85, alpha: 1)).setFill()
            active.fill()
        }
    }
}

class CustomSlider: NSSlider {
    var currentValue: CGFloat = 0

    /// When the user last moved the slider. The widgets poll or observe the system value; applying that
    /// while a finger is on the slider made the knob jump back to a value that was already outdated.
    private var lastUserChange = Date.distantPast
    private var lastHapticStep: Int?

    /// How long after the last user movement system values are ignored. Long enough to cover the
    /// brightness ramp and the CoreAudio notification delay after a drag ends.
    static let userChangeHoldTime: TimeInterval = 1.0

    override func sendAction(_ action: Selector?, to target: Any?) -> Bool {
        // The cell sends the action for every movement of a continuous slider, so this marks user input only.
        lastUserChange = Date()
        // Haptic tick every 10 % of travel, plus a stronger one at the ends.
        let span = maxValue - minValue
        if span > 0 {
            let step = Int(((doubleValue - minValue) / span * 10).rounded())
            if step != lastHapticStep {
                if lastHapticStep != nil {
                    HapticFeedback.instance.tap(type: (step == 0 || step == 10) ? .strong : .weak)
                }
                lastHapticStep = step
            }
        }
        return super.sendAction(action, to: target)
    }

    /// Shows a value read from the system, unless the user is moving the slider or the value is unchanged
    /// (which would only redraw it).
    func showSystemValue(_ value: Float) {
        guard Date().timeIntervalSince(lastUserChange) > Self.userChangeHoldTime,
              abs(floatValue - value) >= 0.5 else { return }
        floatValue = value
    }

    override func setNeedsDisplay(_ invalidRect: NSRect) {
        super.setNeedsDisplay(invalidRect)
    }

    override func awakeFromNib() {
        super.awakeFromNib()
        if (cell?.isKind(of: CustomSliderCell.self)) == false {
            let cell: CustomSliderCell = CustomSliderCell()
            self.cell = cell
        }
    }

    convenience init(knob: NSImage) {
        self.init()
        cell = CustomSliderCell(knob: knob)
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
    }

    /// An NSSlider has no intrinsic width, so on the Touch Bar a slider without a preset "width" collapsed
    /// to ~2 pt and looked missing (measured on an M1). This default sits below the required constraint
    /// that a preset "width" installs (TouchBarController setWidth), so an explicit width still wins.
    static let defaultTouchBarWidth: CGFloat = 150

    func applyDefaultTouchBarWidth() {
        let constraint = widthAnchor.constraint(equalToConstant: CustomSlider.defaultTouchBarWidth)
        constraint.priority = .defaultHigh
        constraint.isActive = true
    }

    /// Applies preset colours and thickness. A slider without a knob icon still uses the system cell,
    /// which cannot be coloured, so it is swapped for a CustomSliderCell first (keeping value and target).
    func apply(style: SliderStyle) {
        if !(cell is CustomSliderCell) {
            let old = (minValue, maxValue, doubleValue, target, action, isContinuous)
            cell = CustomSliderCell()
            minValue = old.0; maxValue = old.1; doubleValue = old.2
            target = old.3; action = old.4; isContinuous = old.5
        }
        guard let custom = cell as? CustomSliderCell else { return }
        custom.activeColor = style.activeColor
        custom.trackColor = style.trackColor
        custom.knobColor = style.knobColor ?? (custom.knobImage == nil ? style.activeColor : nil)
        custom.barHeight = style.height
        custom.isGlass = style.glass
        needsDisplay = true
    }

    func knobImage() -> NSImage {
        let cell = self.cell as! CustomSliderCell
        return cell.knobImage
    }

    func setKnobImage(image: NSImage) {
        let cell = self.cell as! CustomSliderCell
        cell.knobImage = image
    }
}


enum GlassPainter {
    static func drawPill(in rect: NSRect, tint: NSColor, pressed: Bool = false) {
        guard rect.width > 0, rect.height > 0 else { return }
        let radius = min(rect.height / 2, rect.width / 2)
        let pill = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
        let color = tint.usingColorSpace(.deviceRGB) ?? tint

        NSGraphicsContext.saveGraphicsState()
        pill.addClip()

        // Body: translucent tint, a little stronger at the bottom.
        let body = NSGradient(colors: [
            color.withAlphaComponent(pressed ? 0.75 : 0.45),
            color.withAlphaComponent(pressed ? 0.95 : 0.70)
        ])
        body?.draw(in: rect, angle: -90)

        // Shine: white gradient over the top half.
        var shineRect = rect.insetBy(dx: radius * 0.35, dy: 0)
        shineRect.size.height = rect.height * 0.5
        shineRect.origin.y = rect.maxY - shineRect.height
        let shinePath = NSBezierPath(roundedRect: shineRect, xRadius: shineRect.height / 2, yRadius: shineRect.height / 2)
        let shine = NSGradient(colors: [NSColor(white: 1, alpha: pressed ? 0.25 : 0.55), NSColor(white: 1, alpha: 0.0)])
        shine?.draw(in: shinePath, angle: -90)

        // Bottom glow: lighter version of the tint.
        var glowRect = rect
        glowRect.size.height = rect.height * 0.35
        let glow = NSGradient(colors: [NSColor(white: 1, alpha: 0.0), color.blended(withFraction: 0.5, of: .white)?.withAlphaComponent(0.45) ?? color])
        glow?.draw(in: glowRect, angle: -90)

        NSGraphicsContext.restoreGraphicsState()

        // Rim: bright, thin edge.
        let rim = NSBezierPath(roundedRect: rect.insetBy(dx: 0.5, dy: 0.5), xRadius: radius - 0.5, yRadius: radius - 0.5)
        rim.lineWidth = 1
        NSColor(white: 1, alpha: 0.55).setStroke()
        rim.stroke()
    }

    /// Round glass knob.
    static func drawKnob(in rect: NSRect, tint: NSColor) {
        drawPill(in: rect, tint: tint)
    }
}
