import 'package:flutter/material.dart';

/// The bar at the top of every screen: app name, a button with the logged-in user's login
/// (opens their profile), and a logout button.
///
/// `implements PreferredSizeWidget`: Scaffold's `appBar:` only accepts widgets that tell it
/// their height up front, so it can lay out the body below. That's what `preferredSize` is for.
class TopBanner extends StatelessWidget implements PreferredSizeWidget {
  const TopBanner({
    super.key,
    required this.myLogin,
    required this.onOpenMyProfile,
    required this.onLogout,
  });

  /// null while GET /v2/me is still loading (or failed).
  final String? myLogin;

  /// null = button disabled (still loading, or we're already on our own profile).
  final VoidCallback? onOpenMyProfile;
  final VoidCallback onLogout;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    // AppBar adds a back arrow by itself when there is a screen to go back to.
    return AppBar(
      title: const Text('Swiftly'),
      actions: [
        TextButton.icon(
          onPressed: onOpenMyProfile,
          icon: const Icon(Icons.account_circle),
          label: Text(myLogin ?? '…'),
        ),
        IconButton(
          tooltip: 'Log out',
          icon: const Icon(Icons.logout),
          onPressed: onLogout,
        ),
      ],
    );
  }
}
