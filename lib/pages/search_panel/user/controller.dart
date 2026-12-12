import 'dart:math';

import 'package:PiliPlus/models/common/search/user_search_type.dart';
import 'package:PiliPlus/models/search/result.dart';
import 'package:PiliPlus/pages/search_panel/controller.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class SearchUserController
    extends SearchPanelController<SearchUserData, SearchUserItemModel> {
  SearchUserController({
    required super.keyword,
    required super.searchType,
    required super.tag,
  });

  @override
  void onInit() {
    super.onInit();
    userType = UserType.all.obs;
    userOrderType = UserOrderType.def.obs;
  }

  void onShowFilterDialog(BuildContext context) {
    showDesignBottomSheet(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      title: const Text('用户筛选'),
      constraints: BoxConstraints(
        maxWidth: min(640, MediaQuery.shortestSideOf(context)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (context, setState) {
          final theme = Theme.of(context);
          return SingleChildScrollView(
            padding: EdgeInsets.only(
              top: 12,
              left: 16,
              right: 16,
              bottom: 32 + MediaQuery.viewPaddingOf(context).bottom,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(
                      '用户粉丝数及等级排序顺序',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: .w700,
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: () {
                        userOrderType!.value = UserOrderType.def;
                        userType!.value = UserType.all;
                        order = '';
                        setState(() {});
                        onSortSearch(getBack: false, label: '已重置筛选');
                      },
                      child: const Text('重置'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(sheetCtx).maybePop(),
                      child: const Text('完成'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: UserOrderType.values.map(
                    (e) {
                      final isCurr = e == userOrderType!.value;
                      return DesignChoiceChip(
                        selected: isCurr,
                        label: Text(e.label),
                        onSelected: (_) {
                          userOrderType!.value = e;
                          order = e.order;
                          setState(() {});
                          onSortSearch(getBack: false, label: e.label);
                        },
                      );
                    },
                  ).toList(),
                ),
                const SizedBox(height: 20),
                Text(
                  '用户分类',
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: .w700),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: UserType.values.map(
                    (e) {
                      final isCurr = e == userType!.value;
                      return DesignChoiceChip(
                        selected: isCurr,
                        label: Text(e.label),
                        onSelected: (_) {
                          userType!.value = e;
                          setState(() {});
                          onSortSearch(getBack: false, label: e.label);
                        },
                      );
                    },
                  ).toList(),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
