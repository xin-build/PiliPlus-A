import 'package:PiliPlus/common/widgets/multitask/mini_window_route_scope.dart';
import 'package:PiliPlus/pages/fav/note/child_view.dart';
import 'package:PiliPlus/pages/fav/note/controller.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:material_ui/material_ui.dart';

class FavNotePage extends StatefulWidget {
  const FavNotePage({super.key});

  @override
  State<FavNotePage> createState() => _FavNotePageState();
}

class _FavNotePageState extends State<FavNotePage>
    with SingleTickerProviderStateMixin, AutomaticKeepAliveClientMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
    );
  }

  @override
  bool get wantKeepAlive => true;

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: DesignTabBar(
                isScrollable: true,
                controller: _tabController,
                padding: const EdgeInsets.symmetric(horizontal: 8),
                labels: const ['未发布笔记', '公开笔记'],
                onSameTabTap: (index) {
                  try {
                    RouteScope.findScoped<FavNoteController>(
                      context,
                      index == 0 ? 'false' : 'true',
                    ).scrollController.animToTop();
                  } catch (_) {}
                },
              ),
            ),
            // TextButton(
            //   style: TextButton.styleFrom(
            //     foregroundColor: theme.colorScheme.onSurfaceVariant,
            //     visualDensity: VisualDensity.compact,
            //     tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            //   ),
            //   onPressed: () async {
            //     final favNoteController = Get.find<FavNoteController>(
            //         tag: _tabController.index == 0 ? 'false' : 'true');
            //     if (favNoteController.enableMultiSelect.value) {
            //       favNoteController.onDisable();
            //     } else {
            //       if (favNoteController.loadingState.value.isSuccess &&
            //           favNoteController.loadingState.value.data?.isNotEmpty ==
            //               true) {
            //         favNoteController.enableMultiSelect.value = true;
            //       }
            //     }
            //   },
            //   child: const Text('管理'),
            // ),
            // const SizedBox(width: 12),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            physics: const NeverScrollableScrollPhysics(),
            children: const [
              FavNoteChildPage(isPublish: false),
              FavNoteChildPage(isPublish: true),
            ],
          ),
        ),
      ],
    );
  }
}
