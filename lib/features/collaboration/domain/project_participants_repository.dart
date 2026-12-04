import 'entities/managed_space.dart';
import 'entities/project_access_link.dart';
import 'entities/project_invitation.dart';
import 'entities/space_member.dart';

/// Project participant operations, scoped to a project rather than a workspace.
abstract interface class ProjectParticipantsRepository {
  Future<ManagedSpace> space(String id);

  Future<List<SpaceMember>> candidates(String workspaceId);

  Future<({List<SpaceMember> members, List<ProjectInvitation> invitations})>
  members(String id);

  Future<String> myRole(String id);

  Future<String> myId();

  Future<ProjectAccessLink?> link(String id);

  Future<ProjectAccessLink> createLink(String id, String role);

  Future<ProjectAccessLink> changeLinkRole(String id, String role);

  Future<void> revokeLink(String id);

  Future<void> changeRole(String id, String userId, String role);

  Future<void> remove(String id, String userId);

  Future<void> add(String id, String email, String role);
}
