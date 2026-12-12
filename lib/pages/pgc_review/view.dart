import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/models/common/pgc_review_type.dart';
import 'package:PiliPlus/pages/pgc_review/child/controller.dart';
import 'package:PiliPlus/pages/pgc_review/child/view.dart';
import 'package:PiliPlus/pages/pgc_review/post/view.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/extension/theme_ext.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class PgcReviewPage extends StatefulWidget {
  const PgcReviewPage({
    super.key,
    required this.name,
    required this.mediaId,
  });

  final String name;
  final dynamic mediaId;

  @override
  State<PgcReviewPage> createState() => _PgcReviewPageState();
}

class _PgcReviewPageState extends State<PgcReviewPage>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: PgcReviewType.values.length,
      vsync: this,
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    return SimpleScaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          DesignTabBar(
            controller: _tabController,
            isScrollable: true,
            padding: const EdgeInsets.only(left: 6),
            labels: PgcReviewType.values.map((e) => e.label).toList(),
            onSameTabTap: (index) {
              try {
                final item = PgcReviewType.values[index];
                Get.find<PgcReviewController>(
                  tag: '${widget.mediaId}${item.name}',
                ).scrollController.animToTop();
              } catch (_) {}
            },
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              physics: const NeverScrollableScrollPhysics(),
              children: PgcReviewType.values
                  .map(
                    (e) => PgcReviewChildPage(
                      type: e,
                      name: widget.name,
                      mediaId: widget.mediaId,
                    ),
                  )
                  .toList(),
            ),
          ),
        ],
      ),
      fab: Padding(
        padding: .only(
          right: kFloatingActionButtonMargin,
          bottom:
              MediaQuery.viewPaddingOf(context).bottom +
              kFloatingActionButtonMargin,
        ),
        child: DesignFab(
          onPressed: () => showDesignDialog(
            context: context,
            builder: (context) => DesignAlertDialog(
              titleIconRole: AppIconRole.edit,
              title: const Text('发表评价'),
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DialogOption(
                    child: const Text('写短评', style: TextStyle(fontSize: 14)),
                    onPressed: () {
                      Get.back();
                      showDesignBottomSheet(
                        context: context,
                        wrapInDesignSheet: false,
                        useSafeArea: true,
                        isScrollControlled: true,
                        builder: (context) {
                          return PgcReviewPostPanel(
                            name: widget.name,
                            mediaId: widget.mediaId,
                          );
                        },
                      );
                    },
                  ),
                  DialogOption(
                    child: const Text('写长评', style: TextStyle(fontSize: 14)),
                    onPressed: () => Get
                      ..back()
                      ..toNamed(
                        '/webview',
                        parameters: {
                          'url':
                              'https://member.bilibili.com/article-text/mobile?theme=${theme.isDark ? 1 : 0}&media_id=${widget.mediaId}',
                        },
                      ),
                  ),
                ],
              ),
            ),
          ),
          child: const DesignThemeIcon(role: AppIconRole.edit),
        ),
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;
}
