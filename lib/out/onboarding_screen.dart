// import 'package:flutter/material.dart';
// import 'package:easy_localization/easy_localization.dart';
// import 'package:provider/provider.dart';
// import '../provider/language_provider.dart';
// import '../widgets/onboarding_page.dart';
//
// class OnboardingScreen extends StatefulWidget {
//   @override
//   _OnboardingScreenState createState() => _OnboardingScreenState();
// }
//
// class _OnboardingScreenState extends State<OnboardingScreen> {
//   final PageController _pageController = PageController();
//   int _currentPage = 0;
//
//   final List<OnboardingData> _pages = [
//     OnboardingData(
//       image: 'assets/images/onboarding_1.png',
//       titleKey: 'onboarding.title_1',
//       subtitleKey: 'onboarding.subtitle_1',
//     ),
//     OnboardingData(
//       image: 'assets/images/onboarding_2.png',
//       titleKey: 'onboarding.title_2',
//       subtitleKey: 'onboarding.subtitle_2',
//     ),
//     OnboardingData(
//       image: 'assets/images/onboarding_3.png',
//       titleKey: 'onboarding.title_3',
//       subtitleKey: 'onboarding.subtitle_3',
//     ),
//   ];
//
//   void _nextPage() {
//     if (_currentPage < _pages.length - 1) {
//       _pageController.nextPage(
//         duration: const Duration(milliseconds: 300),
//         curve: Curves.easeInOut,
//       );
//     } else {
//       _finishOnboarding();
//     }
//   }
//
//   void _previousPage() {
//     if (_currentPage > 0) {
//       _pageController.previousPage(
//         duration: const Duration(milliseconds: 300),
//         curve: Curves.easeInOut,
//       );
//     }
//   }
//
//   void _finishOnboarding() {
//     // Navigate to main app screen
//     // Replace with your actual main screen navigation
//     Navigator.of(context).pushReplacement(
//       MaterialPageRoute(
//         builder: (context) => const MainAppScreen(),
//       ),
//     );
//   }
//
//   void _skipOnboarding() {
//     _finishOnboarding();
//   }
//
//   @override
//   Widget build(BuildContext context) {
//     final languageProvider = Provider.of<LanguageProvider>(context);
//
//     return Scaffold(
//       body: Stack(
//         children: [
//           // Main page view
//           PageView.builder(
//             controller: _pageController,
//             onPageChanged: (index) {
//               setState(() {
//                 _currentPage = index;
//               });
//             },
//             itemCount: _pages.length,
//             itemBuilder: (context, index) {
//               return OnboardingPageWrapper(
//                 data: _pages[index],
//                 onButtonPressed: _nextPage,
//                 languageProvider: languageProvider,
//                 onLanguagePressed: () => _showLanguageDialog(context, languageProvider),
//                 currentPage: _currentPage,
//                 totalPages: _pages.length,
//                 onSkip: _skipOnboarding,
//               );
//             },
//           ),
//         ],
//       ),
//     );
//   }
//
//   void _showLanguageDialog(BuildContext context, LanguageProvider languageProvider) {
//     showModalBottomSheet(
//       context: context,
//       shape: const RoundedRectangleBorder(
//         borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
//       ),
//       builder: (BuildContext context) {
//         return Container(
//           padding: const EdgeInsets.all(24),
//           child: Column(
//             mainAxisSize: MainAxisSize.min,
//             children: [
//               Text(
//                 'settings.language'.tr(),
//                 style: Theme.of(context).textTheme.titleLarge,
//               ),
//               const SizedBox(height: 16),
//               ...languageProvider.supportedLocales.map((locale) {
//                 return ListTile(
//                   leading: Container(
//                     width: 40,
//                     height: 40,
//                     decoration: BoxDecoration(
//                       color: languageProvider.currentLocale == locale
//                           ? Theme.of(context).colorScheme.primary.withOpacity(0.1)
//                           : Colors.transparent,
//                       borderRadius: BorderRadius.circular(20),
//                       border: Border.all(
//                         color: languageProvider.currentLocale == locale
//                             ? Theme.of(context).colorScheme.primary
//                             : Theme.of(context).colorScheme.outline.withOpacity(0.3),
//                       ),
//                     ),
//                     child: Center(
//                       child: Text(
//                         locale.languageCode.toUpperCase(),
//                         style: TextStyle(
//                           fontWeight: FontWeight.bold,
//                           color: languageProvider.currentLocale == locale
//                               ? Theme.of(context).colorScheme.primary
//                               : Theme.of(context).colorScheme.onSurface,
//                         ),
//                       ),
//                     ),
//                   ),
//                   title: Text(
//                     languageProvider.getLanguageName(locale.languageCode),
//                     style: Theme.of(context).textTheme.bodyLarge?.copyWith(
//                       fontWeight: languageProvider.currentLocale == locale
//                           ? FontWeight.w600
//                           : FontWeight.normal,
//                     ),
//                   ),
//                   trailing: languageProvider.currentLocale == locale
//                       ? Icon(
//                     Icons.check_circle,
//                     color: Theme.of(context).colorScheme.primary,
//                   )
//                       : null,
//                   onTap: () async {
//                     await languageProvider.changeLocale(context, locale);
//                     Navigator.pop(context);
//                   },
//                 );
//               }).toList(),
//             ],
//           ),
//         );
//       },
//     );
//   }
//
//   @override
//   void dispose() {
//     _pageController.dispose();
//     super.dispose();
//   }
// }
//
// class OnboardingData {
//   final String image;
//   final String titleKey;
//   final String subtitleKey;
//
//   OnboardingData({
//     required this.image,
//     required this.titleKey,
//     required this.subtitleKey,
//   });
// }
//
// // Wrapper widget that includes the language selector and skip button
// class OnboardingPageWrapper extends StatelessWidget {
//   final OnboardingData data;
//   final VoidCallback onButtonPressed;
//   final LanguageProvider languageProvider;
//   final VoidCallback onLanguagePressed;
//   final int currentPage;
//   final int totalPages;
//   final VoidCallback onSkip;
//
//   const OnboardingPageWrapper({
//     Key? key,
//     required this.data,
//     required this.onButtonPressed,
//     required this.languageProvider,
//     required this.onLanguagePressed,
//     required this.currentPage,
//     required this.totalPages,
//     required this.onSkip,
//   }) : super(key: key);
//
//   @override
//   Widget build(BuildContext context) {
//     return Stack(
//       children: [
//         // Main onboarding page
//         OnboardingPage(
//           data: data,
//           onButtonPressed: onButtonPressed,
//         ),
//
//         // Top bar with language and skip
//         SafeArea(
//           child: Padding(
//             padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
//             child: Row(
//               mainAxisAlignment: MainAxisAlignment.spaceBetween,
//               children: [
//                 // Language selector
//                 GestureDetector(
//                   onTap: onLanguagePressed,
//                   child: Container(
//                     padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
//                     decoration: BoxDecoration(
//                       color: Colors.white.withOpacity(0.2),
//                       borderRadius: BorderRadius.circular(20),
//                       border: Border.all(
//                         color: Colors.white.withOpacity(0.3),
//                         width: 1,
//                       ),
//                     ),
//                     child: Row(
//                       mainAxisSize: MainAxisSize.min,
//                       children: [
//                         Text(
//                           'us',
//                           style: TextStyle(
//                             color: Colors.white.withOpacity(0.8),
//                             fontSize: 12,
//                             fontWeight: FontWeight.w500,
//                           ),
//                         ),
//                         Text(
//                           languageProvider.currentLanguageCode.toUpperCase(),
//                           style: const TextStyle(
//                             color: Colors.white,
//                             fontSize: 14,
//                             fontWeight: FontWeight.bold,
//                           ),
//                         ),
//                       ],
//                     ),
//                   ),
//                 ),
//
//                 // Skip button (only show if not on last page)
//                 if (currentPage < totalPages - 1)
//                   TextButton(
//                     onPressed: onSkip,
//                     child: Text(
//                       'Skip',
//                       style: const TextStyle(
//                         color: Colors.white,
//                         fontSize: 16,
//                         fontWeight: FontWeight.w500,
//                       ),
//                     ),
//                   ),
//               ],
//             ),
//           ),
//         ),
//       ],
//     );
//   }
// }
//
// // Placeholder main app screen
// class MainAppScreen extends StatelessWidget {
//   const MainAppScreen({Key? key}) : super(key: key);
//
//   @override
//   Widget build(BuildContext context) {
//     return Scaffold(
//       appBar: AppBar(
//         title: Text('common.app_name'.tr()),
//         actions: [
//           IconButton(
//             icon: const Icon(Icons.settings),
//             onPressed: () {
//               // Navigate to settings
//             },
//           ),
//         ],
//       ),
//       body: Center(
//         child: Column(
//           mainAxisAlignment: MainAxisAlignment.center,
//           children: [
//             Icon(
//               Icons.check_circle,
//               size: 80,
//               color: Theme.of(context).colorScheme.primary,
//             ),
//             const SizedBox(height: 24),
//             Text(
//               'common.welcome'.tr(),
//               style: Theme.of(context).textTheme.headlineMedium,
//             ),
//             const SizedBox(height: 16),
//             Text(
//               'Onboarding completed successfully!',
//               style: Theme.of(context).textTheme.bodyLarge,
//             ),
//           ],
//         ),
//       ),
//     );
//   }
// }