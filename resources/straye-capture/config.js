// Copied in by `ctl.sh capture on`: straye-capture (rivo-capture) with every upload provider off, local files only.
// Its server.js reads only these two keys. (Its cfx_capture_* rate limits apply to its own server capture, which snap skips.)
globalThis.CfxCaptureConfig = {
    Providers: {
        fivemanage: { enabled: false },
        discord: { enabled: false },
        custom: { enabled: false }
    },
    DefaultProvider: ""
};
