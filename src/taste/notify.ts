/**
 * Best-effort LOCAL notification that a new "Garšas tests" is waiting for this
 * household member. Fired from the realtime channel when someone else starts a
 * test. Fully guarded: no-ops on web, never throws, and only fires when
 * notification permission is already granted. (Reliable delivery when the app is
 * fully closed would need server push — see push_tokens / register_push_token.)
 */
import { Platform } from 'react-native';
import * as Notifications from 'expo-notifications';
import { L } from '@src/i18n/lv';

/** Ask for notification permission once, only while still undetermined. */
export async function ensureTasteNotifications(): Promise<boolean> {
  if (Platform.OS === 'web') return false;
  try {
    const perm = await Notifications.getPermissionsAsync();
    if (perm.granted || perm.status === 'granted') return true;
    if (perm.status === 'denied' || perm.canAskAgain === false) return false;
    const req = await Notifications.requestPermissionsAsync();
    return req.granted || req.status === 'granted';
  } catch {
    return false;
  }
}

/** Deliver an immediate local notification that points at the given test. */
export async function notifyNewTasteTest(testId: string): Promise<void> {
  if (Platform.OS === 'web') return;
  try {
    const perm = await Notifications.getPermissionsAsync();
    if (!(perm.granted || perm.status === 'granted')) return;
    await Notifications.scheduleNotificationAsync({
      content: { title: L.taste.notifTitle, body: L.taste.notifBody, data: { kind: 'taste', testId } },
      trigger: null, // deliver now
    });
  } catch {
    /* ignore */
  }
}
