class MsgAtContent {
  int? subjectId;
  int? rootId;
  int? targetId;
  int? sourceId;
  int? businessId;
  String? business;
  String? image;
  String? sourceContent;
  String? nativeUri;

  MsgAtContent({
    this.subjectId,
    this.rootId,
    this.targetId,
    this.sourceId,
    this.businessId,
    this.business,
    this.image,
    this.sourceContent,
    this.nativeUri,
  });

  factory MsgAtContent.fromJson(Map<String, dynamic> json) => MsgAtContent(
    subjectId: json['subject_id'] as int?,
    rootId: json['root_id'] as int?,
    targetId: json['target_id'] as int?,
    sourceId: json['source_id'] as int?,
    businessId: json['business_id'] as int?,
    business: json['business'] as String?,
    image: json['image'] as String?,
    sourceContent: json['source_content'] as String?,
    nativeUri: json['native_uri'] as String?,
  );
}
