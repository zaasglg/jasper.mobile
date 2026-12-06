class PlannerChecklistSource {
  const PlannerChecklistSource({
    required this.taskId,
    required this.projectId,
    required this.checklistId,
    required this.itemId,
    this.sectionId,
  });

  final String taskId, projectId, checklistId, itemId;
  final String? sectionId;
}
