import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:innoplay/network.dart';

void main() {
  test('Debug, Profile and Release target iOS 15 for Xcode 27', () {
    final project = File(
      'ios/Runner.xcodeproj/project.pbxproj',
    ).readAsStringSync();
    final targets = RegExp(
      r'IPHONEOS_DEPLOYMENT_TARGET\s*=\s*([^;]+);',
    ).allMatches(project).map((match) => match[1]);
    expect(targets, ['15.0', '15.0', '15.0']);
  });

  test(
    'iOS bundle, declared Bonjour type and the two manual build modes agree',
    () {
      final plist = File('ios/Runner/Info.plist').readAsStringSync();
      expect(plist, contains('<string>$bonjourType</string>'));
      expect(plist, contains('NSLocalNetworkUsageDescription'));
      expect(plist, contains('NSAllowsLocalNetworking'));
      expect(plist, isNot(contains('NSAllowsArbitraryLoads')));
      final project = File(
        'ios/Runner.xcodeproj/project.pbxproj',
      ).readAsStringSync();
      expect(
        'PRODUCT_BUNDLE_IDENTIFIER = at.innotune.ip;'.allMatches(project),
        hasLength(3),
      );
      expect(
        'CODE_SIGN_ENTITLEMENTS = Runner/Runner.entitlements;'.allMatches(
          project,
        ),
        hasLength(3),
      );
      final ci = File('codemagic.yaml').readAsStringSync();
      expect(ci, contains('bundle_identifier: at.innotune.ip'));
      expect(ci, contains('submit_to_app_store: false'));
      expect(ci, contains('submit_to_testflight: false'));
      expect(ci, isNot(contains('triggering:')));
      expect(
        ci.split('  ios-testflight:').first,
        isNot(contains('publishing:')),
      );
      expect(ci, contains('IOS_LMS_BROADCAST:-false'));
    },
  );
}
