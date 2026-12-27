enum HomeRole { owner, admin, member, guest, unknown }

HomeRole parseHomeRole(Object? value) {
  switch (value) {
    case 'owner':
      return HomeRole.owner;
    case 'admin':
      return HomeRole.admin;
    case 'member':
      return HomeRole.member;
    case 'guest':
      return HomeRole.guest;
    default:
      return HomeRole.unknown;
  }
}

extension HomeRoleAccess on HomeRole {
  String get label {
    switch (this) {
      case HomeRole.owner:
        return 'Owner';
      case HomeRole.admin:
        return 'Admin';
      case HomeRole.member:
        return 'Member';
      case HomeRole.guest:
        return 'Guest';
      case HomeRole.unknown:
        return 'Unknown';
    }
  }

  bool get canControlAppliances =>
      this == HomeRole.owner || this == HomeRole.admin || this == HomeRole.member;

  bool get canOpenDoor => this == HomeRole.owner;

  bool get canConfigureAutomation => this == HomeRole.owner || this == HomeRole.admin;

  bool get canEditHome => this == HomeRole.owner || this == HomeRole.admin;

  bool get canInvite => this == HomeRole.owner;

  bool get canChangeRoles => this == HomeRole.owner;

  bool get canViewUserManagement => this == HomeRole.owner || this == HomeRole.admin;

  bool get canRotateDeviceKey => this == HomeRole.owner;

  bool get canSetDoorCode => this == HomeRole.owner;

  bool canRevoke(HomeRole target) {
    if (target == HomeRole.owner || target == HomeRole.unknown) return false;
    if (this == HomeRole.owner) return true;
    return this == HomeRole.admin && target == HomeRole.guest;
  }
}
