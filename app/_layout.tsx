import { useEffect } from 'react';
import { GestureHandlerRootView } from 'react-native-gesture-handler';
import { SafeAreaProvider } from 'react-native-safe-area-context';
import { StatusBar } from 'expo-status-bar';
import { Stack, router } from 'expo-router';
import * as Notifications from 'expo-notifications';
import { QueryClientProvider } from '@tanstack/react-query';
import { queryClient } from '@src/api/queryClient';
import { useAuth } from '@src/auth/store';
import { useActiveHousehold } from '@src/household/active';
import { HouseholdProvider } from '@src/household/context';
import { colors } from '@src/ui/theme';

export default function RootLayout() {
  useEffect(() => {
    void useAuth.getState().bootstrap();
    void useActiveHousehold.getState().hydrate();
  }, []);

  // Tapping a notification opens the right place: a Garšas tests ping → that test,
  // the daily "Pusdienu spēle" reminder → the game. Guarded so a notifications
  // hiccup can never crash launch.
  useEffect(() => {
    let sub: { remove: () => void } | undefined;
    try {
      sub = Notifications.addNotificationResponseReceivedListener((response) => {
        try {
          const data = response?.notification?.request?.content?.data as { kind?: string; testId?: string } | undefined;
          if (data?.kind === 'taste' && data.testId) router.push(`/taste/${data.testId}`);
          else router.push('/game');
        } catch { /* ignore */ }
      });
    } catch { /* ignore */ }
    return () => { try { sub?.remove(); } catch { /* ignore */ } };
  }, []);

  return (
    <GestureHandlerRootView style={{ flex: 1, backgroundColor: colors.bg }}>
      <SafeAreaProvider>
        <QueryClientProvider client={queryClient}>
          <HouseholdProvider>
            <StatusBar style="light" />
            <Stack
              screenOptions={{
                headerShown: false,
                contentStyle: { backgroundColor: colors.bg },
                animation: 'slide_from_right',
              }}
            >
              <Stack.Screen name="scan" options={{ presentation: 'modal', animation: 'slide_from_bottom' }} />
              <Stack.Screen name="household/create" options={{ presentation: 'modal', animation: 'slide_from_bottom' }} />
              <Stack.Screen name="household/join" options={{ presentation: 'modal', animation: 'slide_from_bottom' }} />
              <Stack.Screen name="vote/[sessionId]" options={{ presentation: 'modal', animation: 'slide_from_bottom' }} />
            </Stack>
          </HouseholdProvider>
        </QueryClientProvider>
      </SafeAreaProvider>
    </GestureHandlerRootView>
  );
}
