"""Проверка вывода aapt без сборки APK и Android SDK."""

import unittest

from check_apk_notifications import problems


# Обычный формат aapt: атрибуты с префиксом android, ресурс с именем пакета.
MANIFEST = """N: android=http://schemas.android.com/apk/res/android
  E: manifest (line=2)
    E: uses-permission (line=4)
      A: android:name(0x01010003)="android.permission.POST_NOTIFICATIONS" (Raw: "android.permission.POST_NOTIFICATIONS")
    E: uses-permission (line=5)
      A: android:name(0x01010003)="android.permission.RECEIVE_BOOT_COMPLETED"
    E: application (line=6)
      E: receiver (line=8)
        A: android:name(0x01010003)="org.godotengine.plugin.notification.NotificationReceiver"
      E: receiver (line=10)
        A: android:name(0x01010003)="org.godotengine.plugin.notification.CancelNotificationReceiver"
      E: meta-data (line=12)
        A: android:name(0x01010003)="org.godotengine.plugin.v2.NotificationSchedulerPlugin"
        A: android:value(0x01010024)="org.godotengine.plugin.notification.NotificationSchedulerPlugin"
"""
RESOURCES = """    type 6 configCount=1 entryCount=1
      spec resource 0x7f07005f com.glitchcore.game:drawable/ic_default_notification: flags=0x00000100
      config mdpi:
        resource 0x7f07005f com.glitchcore.game:drawable/ic_default_notification: t=0x03 d=0x00000001
"""


class ApkNotificationsCheck(unittest.TestCase):
    def test_aapt_format(self):
        self.assertEqual(problems(MANIFEST, RESOURCES), [])

    def test_aapt2_format(self):
        manifest = MANIFEST.replace("A: android:", "A: http://schemas.android.com/apk/res/android:")
        resources = "    resource 0x7f07005f drawable/ic_default_notification\n"
        self.assertEqual(problems(manifest, resources), [])

    def test_receiver_must_be_declared_not_just_named(self):
        manifest = MANIFEST.replace("E: receiver (line=10)", "E: service (line=10)")
        self.assertEqual(problems(manifest, RESOURCES), ["в приложении нет приёмника CancelNotificationReceiver"])

    def test_both_receivers_are_required(self):
        manifest = MANIFEST.replace(".NotificationReceiver", ".OtherNotificationReceiver")
        self.assertEqual(problems(manifest, RESOURCES), ["в приложении нет приёмника NotificationReceiver"])

    def test_registration_checks_class_in_application(self):
        manifest = MANIFEST.replace(
            'android:value(0x01010024)="org.godotengine.plugin.notification.NotificationSchedulerPlugin"',
            'android:value(0x01010024)="org.godotengine.plugin.notification.OtherPlugin"',
        )
        self.assertEqual(problems(manifest, RESOURCES), ["в приложении не зарегистрирован модуль уведомлений"])

    def test_missing_permission(self):
        manifest = MANIFEST.replace("android.permission.POST_NOTIFICATIONS", "not.android.permission.POST_NOTIFICATIONS")
        self.assertEqual(problems(manifest, RESOURCES), ["нет разрешения POST_NOTIFICATIONS"])

    def test_forbidden_permissions_including_api_limited_declarations(self):
        for permission in ("SCHEDULE_EXACT_ALARM", "USE_EXACT_ALARM", "REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"):
            with self.subTest(permission=permission):
                extra = (
                    '    E: uses-permission-sdk-23 (line=13)\n'
                    f'      A: android:name(0x01010003)="android.permission.{permission}"\n'
                )
                self.assertEqual(problems(MANIFEST + extra, RESOURCES), [f"лишнее разрешение {permission}"])

    def test_icon_name_must_match_exactly(self):
        resources = RESOURCES.replace("ic_default_notification", "ic_default_notification_small")
        self.assertEqual(problems(MANIFEST, resources), ["нет значка уведомления drawable/ic_default_notification"])

    def test_empty_input_does_not_pass(self):
        self.assertEqual(len(problems("", "")), 6)
