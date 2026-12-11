(function () {
  if (window.HeytapNativeApi) return;
  const cfg = window.__OPPO_CFG__ || {};
  const prefix = '__OPPO_NATIVE_INVOKE__::';

  function emit(method, param, callbackid) {
    try {
      const payload = JSON.stringify({
        method: method,
        param: param,
        callbackid: callbackid
      });
      if (window.OppoNativeBridge && typeof window.OppoNativeBridge.postMessage === 'function') {
        window.OppoNativeBridge.postMessage(payload);
      } else {
        console.log(prefix + payload);
      }
    } catch (e) {}
  }

  function reply(callbackid, result) {
    try {
      if (window.HeytapJsApi && typeof window.HeytapJsApi.callback === 'function' &&
          callbackid !== undefined && callbackid !== null) {
        window.HeytapJsApi.callback(callbackid.toString(), JSON.stringify(result));
      }
    } catch (e) {}
  }

  const methodResults = {
    'accountExternalSdk.getSDKConfig': {
      code: 0,
      msg: 'success!',
      data: cfg.sdkConfig || {}
    },
    'vip.getClientContext': {
      code: 0,
      msg: 'success!',
      data: cfg.clientContext || {}
    },
    'account.getCurrentDomain': {
      code: 0,
      msg: 'success!',
      data: { domain: 'https://uc-client-cn.heytapmobi.com' }
    },
    'account.getEnvInfo': {
      code: 0,
      msg: 'success!',
      data: { envInfo: (cfg.sdkConfig || {}).envInfo || '' }
    },
    'account.getPackageBizk': {
      code: 0,
      msg: 'success!',
      data: { bizk: cfg.bizk || '' }
    },
    'accountExternalSdk.getBizConfig': {
      code: 0,
      msg: 'success!',
      data: cfg.sdkConfig || {}
    },
    'account.refreshToken': {
      code: 0,
      msg: 'success!',
      data: {}
    },
    'vip.reportWebLog': { code: 0, msg: 'success!', data: {} },
    'accountExternalSdk.getSupportThirdLoginTypes': {
      code: 0,
      msg: 'success!',
      data: { loginTypes: [] }
    },
    'accountExternalSdk.isOpLogin': {
      code: 5999,
      msg: 'handleJsApi failed! exception',
      data: {}
    },
    'account.getClientHeader': {
      code: 0,
      msg: 'success!',
      data: {
        'X-Device-Model': (cfg.clientContext || {}).model || 'MI',
        'X-Sys-DUID': cfg.guid || '',
        'X-App-AcPackage': cfg.pkgAccountSdk || '',
        'X-App-AcVersion': cfg.appVersion || 0,
        'X-Sys-RomVersion': '0',
        'X-Sys-AndroidVersion': '31',
        'X-Sys-OsVersion': '12.0.0'
      }
    },
    'account.get_duid': {
      code: 0,
      msg: 'success!',
      data: { duid: cfg.guid || '' }
    },
    'account.updateDomainByRegion': {
      code: 0,
      msg: 'success!',
      data: { domain: 'https://uc-client-cn.heytapmobi.com' }
    },
    'vip.getToken': {
      code: 0,
      msg: 'success!',
      data: {
        accountName: '',
        classifyByAge: '',
        country: '',
        ssoid: cfg.ssoid || '',
        ssoid_s: '',
        token: cfg.token || '',
        token_s: ''
      }
    },
    'vip.getHeaderJson': {
      code: 0,
      msg: 'success!',
      data: JSON.stringify(cfg.vipHeaders || {})
    },
    'vip.setTitle': { code: 0, msg: 'success!', data: {} },
    'vip.setClientTitle': { code: 0, msg: 'success!', data: {} },
    'vip.setPageConfig': { code: 0, msg: 'success!', data: {} },
    'vip.forbidScreenShot': { code: 0, msg: 'success!', data: {} },
    'vip.statisticsDCS': { code: 0, msg: 'success!', data: {} },
    'vip.operateVisitChain': { code: 0, msg: 'success!', data: {} },
    'vip.operateVisitNode': { code: 0, msg: 'success!', data: {} },
    'vip.getVisitSessionInfo': { code: 0, msg: 'success!', data: {} },
    'vip.managePermission': { code: 0, msg: 'success!', data: {} },
    'vip.onStartSmsCode': { code: 0, msg: 'success!', data: {} },
    'common.toast': { code: 0, msg: 'success!', data: {} },
    'verify_sys.get_sensitive_info': { code: 0, msg: 'success!', data: {} }
  };

  window.HeytapNativeApi = {
    getNavBarType: function () { return 0; },
    invoke: function (method, param, callbackid) {
      emit(method, param, callbackid);

      // These complete only after the native child WebView returns.
      if (method === 'account.CallMethodExecutor' ||
          method === 'vip.openAndObserveWebview' ||
          method === 'vip.onFinish' ||
          method === 'accountExternalSdk.setToken') {
        return true;
      }

      setTimeout(function () {
        let result = methodResults[method];
        if (!result) {
          // 新版页面会增加统计/轨迹/权限类方法；未知业务方法默认成功，
          // 否则会直接把登录流程打成“系统异常”。
          if (/^(vip|account|common|verify_sys)\./.test(method)) {
            result = { code: 0, msg: 'success!', data: {} };
          } else {
            result = { code: -1, msg: 'unknown method', data: {} };
          }
        }
        reply(callbackid, result);
      }, 0);
      return true;
    }
  };
})();
