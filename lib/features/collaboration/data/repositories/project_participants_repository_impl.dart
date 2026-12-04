import 'package:dio/dio.dart';

import '../../domain/collaboration_repository.dart';
import '../../domain/entities/managed_space.dart';
import '../../domain/entities/project_access_link.dart';
import '../../domain/entities/project_invitation.dart';
import '../../domain/entities/space_kind.dart';
import '../../domain/entities/space_member.dart';
import '../../domain/project_participants_repository.dart';
import '../models/project_access_link_dto.dart';
import '../models/project_invitation_dto.dart';
import '../models/space_member_dto.dart';
import '../collaboration_repository_impl.dart';

/// All grants and mutations are scoped to a project, never a workspace role.
class ProjectParticipantsRepositoryImpl
    implements ProjectParticipantsRepository {
  ProjectParticipantsRepositoryImpl(this._dio)
    : _collaboration = CollaborationRepositoryImpl(_dio);

  final Dio _dio;
  final CollaborationRepositoryImpl _collaboration;

  String _path(String id) => 'projects/${Uri.encodeComponent(id)}';

  Future<T> _request<T>(Future<T> Function() action) async {
    try {
      return await action();
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      final body = e.response?.data;
      final message = body is Map ? body['message'] : null;
      throw CollaborationException(
        status == 403
            ? 'Недостаточно прав для этого действия.'
            : status == 401
            ? 'Войдите в аккаунт повторно.'
            : status == 404
            ? 'Проект или участник больше недоступен.'
            : (status == 400 || status == 409) && message is String
            ? message
            : 'Не удалось связаться с сервером. Проверьте подключение и повторите попытку.',
      );
    }
  }

  @override
  Future<ManagedSpace> space(String id) =>
      _collaboration.getSpace(SpaceKind.project, id);

  @override
  Future<List<SpaceMember>> candidates(String workspaceId) =>
      _collaboration.candidates(workspaceId);

  @override
  Future<({List<SpaceMember> members, List<ProjectInvitation> invitations})>
  members(String id) => _request(() async {
    final data = (await _dio.get<Map<String, dynamic>>(
      '${_path(id)}/members',
    )).data!;
    return (
      members: (data['members'] as List)
          .map(
            (e) => SpaceMemberDto.fromJson(
              Map<String, dynamic>.from(e as Map),
            ).toEntity(),
          )
          .toList(),
      invitations: (data['pendingInvites'] as List? ?? [])
          .map(
            (e) => ProjectInvitationDto.fromJson(
              Map<String, dynamic>.from(e as Map),
            ).toEntity(),
          )
          .toList(),
    );
  });

  @override
  Future<String> myRole(String id) => _request(
    () async =>
        (await _dio.get<Map<String, dynamic>>(
              '${_path(id)}/members/me',
            )).data!['role']
            as String,
  );

  @override
  Future<String> myId() => _request(
    () async =>
        (await _dio.get<Map<String, dynamic>>('users/me')).data!['id']
            as String,
  );

  @override
  Future<ProjectAccessLink?> link(String id) => _request(() async {
    final data = (await _dio.get<Map<String, dynamic>>(
      '${_path(id)}/invite-link/current',
    )).data;
    return data == null ? null : ProjectAccessLinkDto.fromJson(data).toEntity();
  });

  @override
  Future<ProjectAccessLink> createLink(String id, String role) => _request(
    () async => ProjectAccessLinkDto.fromJson(
      (await _dio.post<Map<String, dynamic>>(
        '${_path(id)}/invite-link/regenerate',
        data: {'role': role},
      )).data!,
    ).toEntity(),
  );

  @override
  Future<ProjectAccessLink> changeLinkRole(String id, String role) => _request(
    () async => ProjectAccessLinkDto.fromJson(
      (await _dio.patch<Map<String, dynamic>>(
        '${_path(id)}/invite-link',
        data: {'role': role},
      )).data!,
    ).toEntity(),
  );

  @override
  Future<void> revokeLink(String id) => _request(() async {
    await _dio.delete<dynamic>('${_path(id)}/invite-link');
  });

  @override
  Future<void> changeRole(String id, String userId, String role) =>
      _request(() async {
        await _dio.patch<dynamic>(
          '${_path(id)}/members/${Uri.encodeComponent(userId)}',
          data: {'role': role},
        );
      });

  @override
  Future<void> remove(String id, String userId) => _request(() async {
    await _dio.delete<dynamic>(
      '${_path(id)}/members/${Uri.encodeComponent(userId)}',
    );
  });

  @override
  Future<void> add(String id, String email, String role) => _request(() async {
    await _dio.post<dynamic>(
      '${_path(id)}/members',
      data: {'email': email.trim().toLowerCase(), 'role': role},
    );
  });
}
