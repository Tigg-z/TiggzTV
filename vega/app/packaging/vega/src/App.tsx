/** TiggzTV on Fire TV with Vega: one web view that shows the TV web app from inside the package. */
import {WebView} from '@amazon-devices/webview';
import * as React from 'react';
import {useEffect} from 'react';
import {BackHandler, StyleSheet, View} from 'react-native';
import {useHideSplashScreenCallback, usePreventHideSplashScreen} from '@amazon-devices/react-native-kepler';

export const App = () => {
  usePreventHideSplashScreen();
  const hideSplashScreen = useHideSplashScreenCallback();

  // Back belongs to the web app: it closes one screen at a time and asks to exit at the last one.
  useEffect(() => {
    const back = BackHandler.addEventListener('hardwareBackPress', () => true);
    return () => back.remove();
  }, []);

  return (
    <View style={styles.full}>
      <WebView
        style={styles.web}
        source={{uri: 'file:///pkg/assets/index.html'}}
        allowSystemKeyEvents
        allowsDefaultMediaControl={false}
        domStorageEnabled
        hasTVPreferredFocus
        javaScriptEnabled
        mediaPlaybackRequiresUserAction={false}
        mixedContentMode="always"
        onLoad={() => hideSplashScreen()}
        onError={({nativeEvent}) => {
          console.error(`load failed: ${nativeEvent.code} ${nativeEvent.description}`);
          hideSplashScreen();
        }}
        onMessage={({nativeEvent}) => {
          if (nativeEvent.data === 'exit') {
            BackHandler.exitApp();
          }
        }}
      />
    </View>
  );
};

const styles = StyleSheet.create({
  full: {flex: 1},
  web: {backgroundColor: '#000000'},
});
