import '../core/utils/permissions.dart';
import '../models/home_models.dart';
import 'backend_functions.dart';

class InvitationService {
  InvitationService(this._functions);

  final BackendFunctions _functions;

  Future<IssuedInvitation> create({
    required String homeId,
    required HomeRole role,
    required int expiresInMinutes,
    bool canControl = false,
    bool canOpenDoor = false,
    int? accessHours,
  }) async {
    final result = await _functions.call('create_invitation', {
      'p_home': homeId,
      'p_role': role.name,
      'p_minutes': expiresInMinutes,
      'p_can_control': canControl,
      'p_can_open_door': canOpenDoor,
      'p_access_hours': accessHours,
    });
    return IssuedInvitation.fromMap(result);
  }

  Future<InvitationPreview> preview(String token) async {
    final result = await _functions.call('preview_invitation', {'p_token': token});
    return InvitationPreview.fromMap(result);
  }

  Future<void> accept(String token) {
    return _functions.call('accept_invitation', {'p_token': token});
  }

  Future<void> revoke({required String homeId, required String invitationId}) {
    return _functions.call('revoke_invitation', {
      'p_home': homeId,
      'p_invitation': invitationId,
    });
  }

  Future<void> updateRole({
    required String homeId,
    required String memberId,
    required HomeRole role,
  }) {
    return _functions.call('update_member_role', {
      'p_home': homeId,
      'p_member': memberId,
      'p_role': role.name,
    });
  }

  Future<void> revokeMember({required String homeId, required String memberId}) {
    return _functions.call('revoke_member', {'p_home': homeId, 'p_member': memberId});
  }

  Future<void> updateGuestAccess({
    required String homeId,
    required String memberId,
    required bool canControl,
    required bool canOpenDoor,
    int? accessHours,
  }) {
    return _functions.call('update_guest_access', {
      'p_home': homeId,
      'p_member': memberId,
      'p_can_control': canControl,
      'p_can_open_door': canOpenDoor,
      'p_access_hours': accessHours,
    });
  }
}
