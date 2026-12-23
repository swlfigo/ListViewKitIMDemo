import UIKit

final class MainTabBarController: UITabBarController {
    override func viewDidLoad() {
        super.viewDidLoad()

        let imVC = IMChatViewController()
        let imNav = UINavigationController(rootViewController: imVC)
        imNav.tabBarItem = UITabBarItem(
            title: "IM 分页聊天",
            image: UIImage(systemName: "bubble.left.and.bubble.right"),
            selectedImage: UIImage(systemName: "bubble.left.and.bubble.right.fill")
        )

        let stickyVC = StickySectionViewController()
        let stickyNav = UINavigationController(rootViewController: stickyVC)
        stickyNav.tabBarItem = UITabBarItem(
            title: "分区悬停 & Pin",
            image: UIImage(systemName: "pin"),
            selectedImage: UIImage(systemName: "pin.fill")
        )

        let autoLayoutVC = AutoLayoutFeedViewController()
        let autoLayoutNav = UINavigationController(rootViewController: autoLayoutVC)
        autoLayoutNav.tabBarItem = UITabBarItem(
            title: "AutoLayout",
            image: UIImage(systemName: "rectangle.compress.vertical"),
            selectedImage: UIImage(systemName: "rectangle.expand.vertical")
        )

        viewControllers = [imNav, stickyNav, autoLayoutNav]
    }
}
