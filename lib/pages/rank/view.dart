import 'package:PiliPlus/common/widgets/flutter/vertical_tabs.dart';
import 'package:PiliPlus/models/common/rank_type.dart';
import 'package:PiliPlus/pages/rank/controller.dart';
import 'package:PiliPlus/pages/rank/zone/view.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:PiliPlus/utils/motion_utils.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class RankPage extends StatefulWidget {
  const RankPage({super.key, this.initialType});

  final RankType? initialType;

  @override
  State<RankPage> createState() => _RankPageState();
}

class _RankPageState extends State<RankPage>
    with AutomaticKeepAliveClientMixin {
  late final RankController _rankController = Get.put(
    RankController(initialType: widget.initialType),
    tag: widget.initialType?.name,
  );

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final theme = Theme.of(context);
    return Row(
      children: [
        _buildTab(theme),
        Expanded(
          child: TabBarView(
            physics: const NeverScrollableScrollPhysics(),
            controller: _rankController.tabController,
            children: RankType.values
                .map(
                  (item) => ZonePage(
                    rid: item.rid,
                    seasonType: item.seasonType,
                  ),
                )
                .toList(),
          ),
        ),
      ],
    );
  }

  Widget _buildTab(ThemeData theme) {
    final tokens = AppDesign.of(context);
    final cs = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.isMaterial ? null : tokens.sidebarColor,
        border: Border(right: BorderSide(color: tokens.hairlineColor)),
      ),
      child: VerticalTabBar(
        dividerWidth: 0,
        isScrollable: true,
        indicatorWeight: tokens.isMiuix ? 3.5 : 3,
        indicatorSize: .tab,
        indicator: tokens.isFluent
            ? BoxDecoration(
                color: tokens.cardColor,
                borderRadius: BorderRadius.all(
                  Radius.circular(tokens.navRadius),
                ),
                border: Border(left: BorderSide(color: cs.primary, width: 3)),
              )
            : (tokens.isMiuix
                  ? BoxDecoration(
                      color: cs.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.all(
                        Radius.circular(tokens.navRadius),
                      ),
                    )
                  : null),
        controller: _rankController.tabController,
        padding: .only(bottom: MediaQuery.paddingOf(context).bottom + 105),
        tabs: RankType.values.map((e) => VerticalTab(text: e.label)).toList(),
        onTap: (index) {
          if (!_rankController.tabController.indexIsChanging) {
            _rankController.animateToTop();
          } else {
            _rankController
              ..tabIndex.value = index
              ..tabController.animateTo(
                index,
                duration: AppMotion.tabDuration,
                curve: AppMotion.decelerateCurve,
              );
          }
        },
      ),
    );
  }
}
