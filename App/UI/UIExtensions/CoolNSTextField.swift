//
//  MFTextField.swift
//  AnimatingKeyCaptureView
//
//  Created by Noah Nübling on 19.07.21.
//

/// Wrapper around NSTextField that makes it a little more sane to use

import Cocoa

class MarkdownTextField: CoolNSTextField {
    
    /// This is intended to be used in IB, and it will parse the string set in IB as markdown automatically
    
    required init?(coder: NSCoder) { /// Init from IB
        
        /// Init super
        super.init(coder: coder)
        
        /// Configure
        _configureForAttributedString()
        
        /// Increase paragraph spacing
        /// - (Should parametrize this probably and put it into CoolNSTextField but whatever)
        /// - Turing this off, because 1. Any linebreak with a `\n` character is considered a new paragraph, so this messes up existing UI strings 2. If we're using several paragraphs in any of the UI text we need to STOP. cause that's too much text.
        if (false) {
            let str = self.attributedStringValue.mutableCopy() as! NSMutableAttributedString;
            str.setValue(5.0, forAttributePath: kMFAttributedStringPath_ParagraphSpacing())
            self.attributedStringValue = str
        }
        
        /// Fill out attributedString
        ///     With textField properties
        #if false
        {
            var str = self.attributedStringValue.copy() as! NSAttributedString /// attributedStringValue is empty from what I've seen
            if let font = self.font {
                str = str.adding(font, for: nil)
            }
            str = str.adding(self.alignment, for: nil)
            if let color = self.textColor {
                str = str.adding(color, for: nil)
            }
        }
        #endif
        
        /// Disable orphaned words [Oct 2025]
        if (false) { /// Disable cause I'm not sure this has unintended consequences. See `getIntentionalFontAttributes` mechanism [Oct 2025] || Also note that this won't apply for all textfields in the app. E.g. NSAlerts.
            let str = self.attributedStringValue.mutableCopy() as! NSMutableAttributedString
            str.setValue(NSParagraphStyle.LineBreakStrategy.pushOut.rawValue, forAttributePath: kMFAttributedStringPath_LineBreakStrategy())
            self.attributedStringValue = str
        }
        
        /// Parse md
        /// - We need to pass in the original markdown string so the original attributes can be kept as base. Otherwise the font will be set to system default font at default size on markup elements where e.g. bold is applied and that will make the bodl text much too large.
        /// - I remember this working before some other way but I don't understand how it could've worked before without this method.
        /// -  Edit: Seems we were using `addingStringAttributes(asBase:)` but I still don't get how that worked. I tried the old code again and it definitely doesn't work anymore. Whatttt
        ///        It still worked in commit 2463689a86ef44f9631fda01b089e1f51f52e350
        ///        Update: Works now (after some refactors) We might have forgotten `fillOutBase: false` (Maybe MarkdownParser shouldn't have that feature to begin with.) [Oct 2025]
        
        guard let md = MarkdownParser.attributedString(withCoolMarkdown: self.stringValue) else { return }
        assignAttributedStringKeepingBase(&self.attributedStringValue, md)
    }
    
}

class CoolNSTextField: NSTextField {
    
    // MARK: Custom init
    
    // TODO: I expected this to init with NSLineBreakStrategyPushOut as the default. Maybe add that. [Nov 2025]
    //      Also expected us to use this over NSTextField everywhere – we don't
    
    convenience init(hintWithString hintString: String) { /// Wny is this not in a NSTextField extension?
        ///
        self.init(labelWithString: hintString)
        self.textColor = .secondaryLabelColor
        self.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
    }
    convenience init(hintWithAttributedString hintString: NSAttributedString) { /// Wny is this not in a NSTextField extension?
        
        let hintString = hintString.mutableCopy() as! NSMutableAttributedString
        hintString.fillOutBaseAttributes(NSAttributedString.hintAttributes())
        
        self.init(labelWithAttributedString: hintString)
        _configureForAttributedString()
    }
    
    // MARK: - Links
    
//    override func resetCursorRects() {
//        /// Keep normal cursor despite setting `isSelectable` true.
//        ///     Stops working after the field has been clicked
//
//        addCursorRect(bounds, cursor: .arrow)
//    }
    
    @objc fileprivate func _configureForAttributedString() {
        
        /// Make it use attributedString
        ///     I think this will make is so the attributedStringValue actually has the attributes set for the textField in IB. Not totally sure.
        self.allowsEditingTextAttributes = true
        
        /// Make clickable so links work
        /// This also makes the cursor an inseration cursor on hover which is weird
        /// Src: https://developer.apple.com/library/archive/qa/qa1487/_index.html
        
        self.allowsEditingTextAttributes = true
        self.isSelectable = true
    }
    
    // MARK: - Screenshots
    
    override func takeImage() -> NSImage? {
        
        /// Find the original implementation of `image()` in `NSView+Extensions.swift`
        
        /// This alternate version is necessary for properly screenshotting NSTextField. Noooot sure what's going on
        ///     What might be going on is that the layout system works with a separate frame from self.frame. The only API function to interact with this layoutFrame is fittingSize(). To screenshot the part of the view that the layout system will work with / make visible we need to: first force self.frame.size to equal the fittingSize, and then take the screenshot.
        
        let fittingSize = self.fittingSize
        
        var deactivatedConstraints: [NSLayoutConstraint] = []
        for const in self.constraints {
            if const.firstAttribute == .width || const.firstAttribute == .height {
                deactivatedConstraints.append(const)
                const.isActive = false
            }
        }
        
        let fittingWidthConst = self.widthAnchor.constraint(equalToConstant: fittingSize.width)
        fittingWidthConst.isActive = true
        let fittingHeightConst = self.heightAnchor.constraint(equalToConstant: fittingSize.height)
        fittingHeightConst.isActive = true
        
        self.needsLayout = true
        self.layoutSubtreeIfNeeded()
        
        let image = super.takeImage()

        fittingWidthConst.isActive = false
        fittingHeightConst.isActive = false
        for const in deactivatedConstraints {
            const.isActive = true
        }
        
        return image
    }
    
    // MARK: - Frame and size
    
    override func size() -> NSSize {
        /// Use instead of self.frame.size
        ///     self.frame.size is wrong for NSTextField. It's different than the size it is actually displayed at. Even after calling layoutSubTreeIfNeeded).
        ///     Using `fittingSize` gets the correct result
        ///     But this might break things if self's size is controlled by a constraint to a superview (because fittingSize ignores superviews)
        ///         No idea how we could handle that case
        return self.fittingSize
    }
    
    override var fittingSize: NSSize {
        return super.coolFittingSize()
    }
    
    // MARK: - First responder status
    
    /// Src: https://stackoverflow.com/questions/25692122/how-to-detect-when-nstextfield-has-the-focus-or-is-its-content-selected-cocoa
    /// Provides sane firstResponder functions for subclasses
    /// The normal firstResponder functions don't work, because NSTextField does delegate text editing to the enclosing windows' fieldEditor.
    /// The result is that resignFirstResponder is called right after becomeFirstResponder making both functions pretty useless.
    ///     Edit: Except that on my system (Big Sur) resignFirstResponder is always called __before__ becomeFirstResponder making things even more confusing.
    ///         -> I have a suspicion, that this is not the case on older OSs / other systems, based on what I read on Stack Overflow. We should look into using our custom ModCaptureFieldEditor to gain info on when first responder is resigned / attained in a robust way that will surely work on any macOS version.
    
    var expectingFieldEditor = false
    var isCoolFirstResponder = false
    
    override func resignFirstResponder() -> Bool {
        /// For some reason resignFirstResponder() is always called before becomeFirstResponder() ?
        
        let success = super.resignFirstResponder()
        
        print("Raw resignFirstResponder")
        
        if success {
            expectingFieldEditor = true
        }
        
        return success
        
    }
    
    override func becomeFirstResponder() -> Bool {
        
        if !self.coolValidateProposedFirstResponder() { return false }
        
        let success = super.becomeFirstResponder()
        
        print("Raw becomeFirstResponder")
        
        if success && expectingFieldEditor {
            /// Call cool function
            self.isCoolFirstResponder = true
            self.coolDidBecomeFirstResponder()
            
        }
        expectingFieldEditor = false
        
        return success
    }
    
    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        
        print("textEndEditing")
        
        /// Call cool function
        if self.isCoolFirstResponder {
            self.isCoolFirstResponder = false
            self.coolDidResignFirstResponder()
        }
    }
    
    /// Subclass overridable firstResponder functions
    
    func coolValidateProposedFirstResponder() -> Bool {
        return true
    }
    
    func coolDidBecomeFirstResponder() {
        /// Override
    }
    
    func coolDidResignFirstResponder() {
        /// Override
    }
    
    
}
