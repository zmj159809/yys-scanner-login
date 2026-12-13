import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/services.dart';

import '../storage/account_vault.dart';
import 'http.dart';
import 'oppo_consts.dart';
import 'oppo_game_sdk.dart';
import 'oppo_open_account.dart';

class OppoDeviceIdentity {
  const OppoDeviceIdentity({
    required this.guidUuid,
    required this.guid,
    required this.vaid,
  });

  final String guidUuid;
  final String guid;
  final String vaid;

  static Future<OppoDeviceIdentity> load(
    AccountVault vault, {
    String gameId = AccountVault.defaultGameId,
  }) async {
    var uuid = await vault.loadOrCreateChannelValue(
      gameId: gameId,
      channel: 'oppo',
      field: 'guid_uuid',
      create: _randomHex32,
    );
    uuid = OppoNativeConsts.normalizeUuid32(uuid);
    if (uuid.isEmpty) {
      uuid = _randomHex32();
      await vault.saveChannelValue(
        gameId: gameId,
        channel: 'oppo',
        field: 'guid_uuid',
        value: uuid,
      );
    }
    var vaid = await vault.loadOrCreateChannelValue(
      gameId: gameId,
      channel: 'oppo',
      field: 'vaid',
      create: () => OppoNativeConsts.generateVaid(uuid),
    );
    if (!RegExp(r'^\d{8}[0-9a-f]{32}$').hasMatch(vaid)) {
      vaid = OppoNativeConsts.generateVaid(uuid);
      await vault.saveChannelValue(
        gameId: gameId,
        channel: 'oppo',
        field: 'vaid',
        value: vaid,
      );
    }
    return OppoDeviceIdentity(
      guidUuid: uuid,
      guid: OppoNativeConsts.pkgHost + uuid,
      vaid: vaid,
    );
  }

  static String _randomHex32() {
    const chars = '0123456789abcdef';
    final rng = Random.secure();
    return List.generate(32, (_) => chars[rng.nextInt(16)]).join();
  }
}

class OppoPreparedLogin {
  const OppoPreparedLogin({
    required this.tokens,
    required this.state,
    required this.userLogin,
    required this.roles,
  });

  final OppoLoginTokens tokens;
  final OppoOpenAccountState state;
  final OppoUserLoginResult userLogin;
  final List<OppoGameAccount> roles;
}

class OppoIssuedTicket {
  const OppoIssuedTicket({
    required this.account,
    required this.ticket,
    required this.age,
    required this.state,
  });

  final OppoGameAccount account;
  final String ticket;
  final int age;
  final OppoOpenAccountState state;
}

class OppoLogin {
  OppoLogin(
    this.dio, {
    required this.udid,
    required this.vaid,
    required this.guid,
    required this.guidUuid,
    this.pkgName = 'com.netease.onmyoji.nearme.gamecenter',
    OppoOpenAccount? openAccount,
    OppoGameSdk? gameSdk,
  }) : openAccount =
           openAccount ?? OppoOpenAccount(dio, guid: guid, guidUuid: guidUuid),
       gameSdk = gameSdk ?? OppoGameSdk(dio, udid: udid, vaid: vaid);

  final Dio dio;
  final String udid;
  final String vaid;
  final String guid;
  final String guidUuid;
  final String pkgName;
  final OppoOpenAccount openAccount;
  final OppoGameSdk gameSdk;

  Future<OppoPreparedLogin> prepare({
    required Map<String, dynamic> loginResp,
    required OppoOpenAccountState state,
    String deviceId = '',
  }) async {
    final tokens = OppoLoginTokens.fromJson(loginResp);
    var working = await _ensureAuthorized(tokens, state, deviceId);
    var secondary = _pickSecondaryOrEmpty(tokens, working);
    if (secondary.isEmpty) {
      working = await _refresh(tokens, working);
      secondary = _pickSecondaryOrEmpty(tokens, working);
    }
    if (secondary.isEmpty) {
      throw ProtocolException('oppo_login', '未找到 OPPO secondaryToken，请重新登录');
    }
    var user = await gameSdk.userLogin(
      pkgName: pkgName,
      secondaryToken: secondary,
    );
    if (!user.ok || user.ticket.isEmpty) {
      working = await _refresh(tokens, working);
      secondary = _pickSecondaryOrEmpty(tokens, working);
      if (secondary.isEmpty) {
        throw ProtocolException('oppo_login', 'OPPO 刷新后仍未返回 secondaryToken');
      }
      user = await gameSdk.userLogin(
        pkgName: pkgName,
        secondaryToken: secondary,
      );
    }
    if (!user.ok || user.ticket.isEmpty) {
      throw ProtocolException(
        'oppo_gamesdk',
        'OPPO 游戏登录失败${user.message.isEmpty ? '' : ': ${user.message}'}',
      );
    }
    final roles = await gameSdk.latestRoles(
      pkgName: pkgName,
      secondaryToken: secondary,
    );
    if (!roles.ok) {
      throw ProtocolException(
        'oppo_gamesdk',
        'OPPO 账号角色查询失败${roles.message.isEmpty ? '' : ': ${roles.message}'}',
      );
    }
    if (roles.accounts.isEmpty) {
      throw ProtocolException(
        'oppo_gamesdk',
        '该 OPPO 账号下没有可用的阴阳师角色，请先在 OPPO 官方客户端登录一次游戏',
      );
    }
    return OppoPreparedLogin(
      tokens: tokens,
      state: working,
      userLogin: user,
      roles: roles.accounts,
    );
  }

  Future<OppoIssuedTicket> issueTicket({
    required Map<String, dynamic> loginResp,
    required OppoOpenAccountState state,
    required String accountId,
    String deviceId = '',
  }) async {
    final prepared = await prepare(
      loginResp: loginResp,
      state: state,
      deviceId: deviceId,
    );
    OppoGameAccount? selected;
    for (final account in prepared.roles) {
      if (account.accountId == accountId) {
        selected = account;
        break;
      }
    }
    if (selected == null) {
      throw ProtocolException(
        'oppo_gamesdk',
        '该 OPPO 账号下没有找到已保存的角色，请重新登录并选择角色',
      );
    }
    return OppoIssuedTicket(
      account: selected,
      ticket: prepared.userLogin.ticket,
      age: prepared.userLogin.age,
      state: prepared.state,
    );
  }

  Future<OppoOpenAccountState> _ensureAuthorized(
    OppoLoginTokens tokens,
    OppoOpenAccountState state,
    String deviceId,
  ) async {
    if (state.authorizeSuccess) return state;
    final effectiveDevice = state.deviceId.isNotEmpty
        ? state.deviceId
        : (deviceId.isNotEmpty ? deviceId : tokens.deviceId);
    final result = await openAccount.authorize(
      idToken: tokens.idToken,
      deviceId: effectiveDevice,
      sessionTicket: state.sessionTicket,
    );
    if (!result.success) {
      throw ProtocolException('oppo_authorize', 'OPPO 授权被拒绝，请重新登录');
    }
    return state.copyWith(
      authorize: result.raw,
      authorizeSuccess: true,
      bizToken: result.bizToken,
      deviceId: result.deviceId.isNotEmpty ? result.deviceId : effectiveDevice,
      sessionTicket: result.sessionTicket,
    );
  }

  Future<OppoOpenAccountState> _refresh(
    OppoLoginTokens tokens,
    OppoOpenAccountState state,
  ) async {
    final effectiveDevice = state.deviceId.isNotEmpty
        ? state.deviceId
        : tokens.deviceId;
    final result = await openAccount.refresh(
      refreshToken: tokens.refreshToken,
      ssoid: tokens.ssoid,
      primaryToken: tokens.primaryToken,
      refreshTicket: tokens.refreshTicket,
      accessToken: tokens.accessToken,
      secondaryTokenMap: state.secondaryTokenMap.isNotEmpty
          ? state.secondaryTokenMap
          : tokens.secondaryTokenMap,
      deviceId: effectiveDevice,
      sessionTicket: state.sessionTicket,
    );
    if (!result.success) {
      throw ProtocolException('oppo_refresh', 'OPPO 登录凭据已失效，请重新登录');
    }
    final mergedSec = <String, String>{
      ...tokens.secondaryTokenMap,
      ...state.secondaryTokenMap,
      ...result.secondaryTokenMap,
    };
    final mergedBiz = <String, dynamic>{
      ...state.bizToken,
      ...result.v3TokenResp,
    };
    return state.copyWith(
      refresh: result.raw,
      secondaryTokenMap: mergedSec,
      bizToken: mergedBiz,
      deviceId: result.deviceId.isNotEmpty ? result.deviceId : effectiveDevice,
      sessionTicket: result.sessionTicket,
    );
  }

  static String _pickSecondaryOrEmpty(
    OppoLoginTokens tokens,
    OppoOpenAccountState state,
  ) {
    final fromState = state.pickSecondaryToken(OppoNativeConsts.pkgHost);
    if (fromState.isNotEmpty) return fromState;
    final fromLogin = tokens.secondaryTokenMap[OppoNativeConsts.pkgHost] ?? '';
    if (fromLogin.isNotEmpty) return fromLogin;
    if (tokens.secondaryTokenMap.length == 1) {
      return tokens.secondaryTokenMap.values.first;
    }
    return '';
  }
}

class OppoNativeLoginResult {
  const OppoNativeLoginResult({
    required this.status,
    this.loginResp,
    this.code,
    this.message,
  });

  final String status;
  final Map<String, dynamic>? loginResp;
  final String? code;
  final String? message;

  bool get isOk => status == 'ok' && loginResp != null;
  bool get isCancelled => status == 'cancelled';
}

class OppoNativeBridge {
  OppoNativeBridge({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel('yys/oppo');

  final MethodChannel _channel;

  Future<OppoNativeLoginResult> login(String configJson) async {
    final raw = await _channel.invokeMethod<Map>('login', {
      'config': configJson,
    });
    if (raw == null) {
      return const OppoNativeLoginResult(
        status: 'error',
        code: 'EMPTY',
        message: 'OPPO 原生登录未返回结果',
      );
    }
    final map = raw.cast<Object?, Object?>();
    final status = map['status']?.toString() ?? 'error';
    if (status == 'ok') {
      final respText = map['loginResp']?.toString() ?? '';
      if (respText.isEmpty) {
        return const OppoNativeLoginResult(
          status: 'error',
          code: 'EMPTY_LOGIN_RESP',
          message: 'OPPO 登录页未返回 loginResp',
        );
      }
      try {
        final decoded = jsonDecode(respText) as Map<String, dynamic>;
        return OppoNativeLoginResult(status: 'ok', loginResp: decoded);
      } catch (_) {
        return const OppoNativeLoginResult(
          status: 'error',
          code: 'BAD_LOGIN_RESP',
          message: 'OPPO 登录响应格式异常',
        );
      }
    }
    if (status == 'cancelled') {
      return const OppoNativeLoginResult(status: 'cancelled');
    }
    return OppoNativeLoginResult(
      status: 'error',
      code: map['code']?.toString(),
      message: map['message']?.toString() ?? 'OPPO 登录失败',
    );
  }
}
