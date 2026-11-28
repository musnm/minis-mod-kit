//
//  StealthJS.swift
//  Reverse/Web
//
//  注入到内置浏览器的反指纹脚本。对应魔改版 StealthJS / CaptureView。
//  分节与二进制里的注释一致：
//    canvas 指纹噪声 / WebGL 参数归一化 / AudioContext 指纹微扰 /
//    WebRTC 本地 IP 泄露遮蔽 / CDP 与自动化注入残留 / permissions 查询一致性 / 遮蔽 chrome 缺失
//
//  GPL-3.0
//

import Foundation

public enum StealthJS {

    public static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "reverse.stealth.enabled") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "reverse.stealth.enabled") }
    }

    /// 固定 seed：同一设备同一站点噪点稳定，避免会话间指纹漂移
    public static var seed: Int {
        get { UserDefaults.standard.object(forKey: "reverse.stealth.seed") as? Int ?? 20260101 }
        set { UserDefaults.standard.set(newValue, forKey: "reverse.stealth.seed") }
    }

    public static func makeScript(seed: Int = seed) -> String {
        payload.replacingOccurrences(of: "__SEED__", with: String(seed))
    }

    private static let payload = #"""
    (function () {
      'use strict';
      if (window.__stealthInstalled) return;
      window.__stealthInstalled = true;

      var SEED = __SEED__;
      function hash(str) {
        var h = SEED | 0;
        for (var i = 0; i < str.length; i++) { h = (h * 31 + str.charCodeAt(i)) | 0; }
        return h >>> 0;
      }
      function rand(seedStr) {
        var x = hash(seedStr) || 1;
        x ^= x << 13; x >>>= 0; x ^= x >> 17; x ^= x << 5; x >>>= 0;
        return x / 4294967296;
      }
      function urlKey() { try { return location.host + location.pathname; } catch (e) { return 'x'; } }

      // ---- canvas 指纹噪声 ----
      (function () {
        var proto = HTMLCanvasElement.prototype;
        var origGetImageData = CanvasRenderingContext2D.prototype.getImageData;
        CanvasRenderingContext2D.prototype.getImageData = function () {
          var data = origGetImageData.apply(this, arguments);
          var r = rand(urlKey() + ':' + arguments[0] + ':' + arguments[1]);
          if (r < 0.5) { data.data[0] = (data.data[0] + 1) & 255; }
          return data;
        };
        var origToDataURL = proto.toDataURL;
        proto.toDataURL = function () {
          var out = origToDataURL.apply(this, arguments);
          if (hash(urlKey()) % 7 === 0) {
            out = out.replace(/.$/, function (c) { return c === 'A' ? 'B' : 'A'; });
          }
          return out;
        };
      })();

      // ---- WebGL 参数归一化 ----
      (function () {
        var spoof = {
          37445: 'Apple Inc.',                                  // UNMASKED_VENDOR_WEBGL
          37446: 'Apple GPU',                                    // UNMASKED_RENDERER_WEBGL
          7936: 'WebKit',                                        // VENDOR
          7937: 'WebKit WebGL'                                   // RENDERER
        };
        ['WebGLRenderingContext', 'WebGL2RenderingContext'].forEach(function (name) {
          var Ctor = window[name];
          if (!Ctor) return;
          var orig = Ctor.prototype.getParameter;
          Ctor.prototype.getParameter = function (p) {
            if (spoof.hasOwnProperty(p)) return spoof[p];
            return orig.apply(this, arguments);
          };
          var origExt = Ctor.prototype.getSupportedExtensions;
          Ctor.prototype.getSupportedExtensions = function () {
            var list = origExt.apply(this, arguments) || [];
            return list.filter(function (e) { return e.indexOf('WEBGL_debug_renderer_info') < 0; });
          };
        });
      })();

      // ---- AudioContext 指纹微扰 ----
      (function () {
        var orig = AnalyserNode.prototype.getFloatFrequencyData;
        AnalyserNode.prototype.getFloatFrequencyData = function (array) {
          orig.apply(this, arguments);
          var r = rand(urlKey() + ':audio');
          for (var i = 0; i < array.length; i++) { array[i] += (r - 0.5) * 1e-4; }
        };
      })();

      // ---- WebRTC 本地 IP 泄露遮蔽 ----
      (function () {
        var Orig = window.RTCPeerConnection;
        if (!Orig) return;
        var Wrapped = function (config) {
          config = config || {};
          config.iceTransportPolicy = 'relay';
          var pc = new Orig(config);
          var origAdd = pc.addEventListener;
          pc.addEventListener = function (type, listener, opts) {
            if (type === 'icecandidate' && typeof listener === 'function') {
              return origAdd.call(pc, type, function (event) {
                if (event.candidate && /typ (host|srflx)/.test(event.candidate.candidate)) return;
                return listener.call(pc, event);
              }, opts);
            }
            return origAdd.call(pc, type, listener, opts);
          };
          return pc;
        };
        Wrapped.prototype = Orig.prototype;
        window.RTCPeerConnection = Wrapped;
      })();

      // ---- CDP / 自动化注入残留 ----
      (function () {
        Object.keys(window).forEach(function (k) {
          if (/^(cdc_|_phantom|__playwright|__puppeteer|__selenium|_Selenium|domAutomation|__nightmare)/.test(k)) {
            try { delete window[k]; } catch (e) {}
          }
        });
        try { Object.defineProperty(navigator, 'webdriver', { get: function () { return false; } }); } catch (e) {}
      })();

      // ---- permissions 查询一致性 ----
      (function () {
        if (!navigator.permissions || !navigator.permissions.query) return;
        var orig = navigator.permissions.query.bind(navigator.permissions);
        navigator.permissions.query = function (desc) {
          return orig(desc).then(function (status) {
            if (desc && desc.name === 'notifications' && Notification.permission === 'default') {
              try { Object.defineProperty(status, 'state', { get: function () { return 'denied'; } }); } catch (e) {}
            }
            return status;
          });
        };
      })();

      // ---- 遮蔽 chrome 缺失 ----
      (function () {
        if (window.chrome) return;
        window.chrome = {
          runtime: { onMessage: { addListener: function () {} }, sendMessage: function () {} },
          loadTimes: function () { return { requestTime: Date.now() / 1000, startLoadTime: Date.now() / 1000 }; },
          csi: function () { return { startE: Date.now(), onloadT: Date.now(), pageT: 100, tran: 15 }; },
          app: { isInstalled: false }
        };
      })();
    })();
    """#
}
