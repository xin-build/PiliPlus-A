import 'package:PiliPlus/common/widgets/scaffold/simple_scaffold.dart';
import 'package:PiliPlus/common/widgets/scroll_physics.dart' show tabBarView;
import 'package:PiliPlus/pages/fan/view.dart';
import 'package:PiliPlus/pages/follow/child/child_view.dart';
import 'package:PiliPlus/pages/follow_search/view.dart';
import 'package:PiliPlus/pages/share/view.dart' show UserModel;
import 'package:PiliPlus/router/app_page.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/app_theme_icons.dart';
import 'package:PiliPlus/utils/design_style.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

class ContactPage extends StatefulWidget {
  const ContactPage({super.key, this.isFromSelect = true});

  final bool isFromSelect;

  @override
  State<ContactPage> createState() => _ContactPageState();
}

class _ContactPageState extends State<ContactPage>
    with SingleTickerProviderStateMixin {
  late final mid = Accounts.main.mid;
  late final TabController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void onSelect(UserModel userModel) {
    Get.back(result: userModel);
  }

  @override
  Widget build(BuildContext context) {
    return SimpleScaffold(
      appBar: AppBar(
        title: const Text('通讯录'),
        actions: [
          IconButton(
            onPressed: () async {
              final UserModel? userModel = await Navigator.of(context).push(
                AppGetPageRoute(
                  page: () => FollowSearchPage(
                    mid: mid,
                    isFromSelect: widget.isFromSelect,
                  ),
                ),
              );
              if (userModel != null) {
                Get.back(result: userModel);
              }
            },
            icon: const DesignThemeIcon(role: AppIconRole.search),
          ),
          const SizedBox(width: 16),
        ],
      ),
      body: Column(
        children: [
          DesignTabBar(
            controller: _controller,
            isScrollable: false,
            padding: EdgeInsets.zero,
            labels: const ['我的关注', '我的粉丝'],
          ),
          Expanded(
            child: tabBarView(
              controller: _controller,
              children: [
                FollowChildPage(
                  mid: mid,
                  onSelect: widget.isFromSelect ? onSelect : null,
                ),
                FansPage(
                  showName: false,
                  onSelect: widget.isFromSelect ? onSelect : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
