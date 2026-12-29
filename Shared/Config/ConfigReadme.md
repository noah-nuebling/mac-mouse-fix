#  Notes on config

- When you copy over a real `config.plist` to `default_config.plist`, make sure to reset the `State` values
- `Remaps` in `default_config.plist` should be empty.
    - It will be programmatically replaced with one of the `defaultRemaps`


## Version Changes

Here, we document, what exactly changed as we increased the configVersion

**21 -> 22**

- "License.trial.lastUseDate" is now stored in `SecureStorage` instead of config. 
    - This is to prevent bug where trial counter would go up too fast when the user switched between machines frequently (I think it resolves this) (See https://github.com/noah-nuebling/mac-mouse-fix/discussions/743#discussioncomment-8050398)
    - This should require any config repairing.


    Update: [Jun 7 2025] ... Oup we forgot to ever update this. It's probably better to keep comments like these local to the updating code. 

**24 -> 25**

- Add the new `Haptics` section (copied from `default_config.plist`).
    - `Haptics.enabled` is `false`, so this migration doesn't change behavior for existing users.
    - See `Haptics.md` for the related protocol and hardware-verification notes.

**25 -> 26**

- Add `Haptics.gestureWaveforms` with `-1` for every gesture outcome, meaning "use the global `Haptics.waveform`". Existing configs keep their current sound; users can override the waveform per gesture in the Haptics tab.
