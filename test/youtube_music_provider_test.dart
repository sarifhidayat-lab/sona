import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sona/models/yt_engine_mode.dart';
import 'package:sona/providers/youtube_music_provider.dart';

void main() {
  group('YouTubeEngineMode', () {
    test('parses stored values and defaults to auto', () {
      expect(YouTubeEngineMode.fromStorage('auto'), YouTubeEngineMode.auto);
      expect(YouTubeEngineMode.fromStorage('direct'), YouTubeEngineMode.direct);
      expect(YouTubeEngineMode.fromStorage('webview'), YouTubeEngineMode.webView);
      expect(YouTubeEngineMode.fromStorage('WEBVIEW'), YouTubeEngineMode.webView);
      expect(YouTubeEngineMode.fromStorage(null), YouTubeEngineMode.auto);
      expect(YouTubeEngineMode.fromStorage('unknown'), YouTubeEngineMode.auto);
    });
  });

  group('YouTubeMusicProvider.appendPotParam', () {
    test('appends pot with ? or & and avoids duplicates', () {
      expect(
        YouTubeMusicProvider.appendPotParam('https://rr1.googlevideo.com/videoplayback', 'tok123'),
        'https://rr1.googlevideo.com/videoplayback?pot=tok123',
      );
      expect(
        YouTubeMusicProvider.appendPotParam('https://rr1.googlevideo.com/videoplayback?itag=251', 'tok+1/2'),
        'https://rr1.googlevideo.com/videoplayback?itag=251&pot=tok%2B1%2F2',
      );
      expect(
        YouTubeMusicProvider.appendPotParam('https://rr1.googlevideo.com/videoplayback?itag=251&pot=existing', 'newTok'),
        'https://rr1.googlevideo.com/videoplayback?itag=251&pot=existing',
      );
      expect(
        YouTubeMusicProvider.appendPotParam('https://rr1.googlevideo.com/videoplayback?itag=251', ''),
        'https://rr1.googlevideo.com/videoplayback?itag=251',
      );
    });
  });

  group('YouTubeMusicProvider InnerTube + PO Token', () {
    Map<String, dynamic> okPlayerJson(String streamUrl) => {
          'playabilityStatus': {'status': 'OK'},
          'streamingData': {
            'expiresInSeconds': '7200',
            'adaptiveFormats': [
              {
                'mimeType': 'audio/webm; codecs="opus"',
                'bitrate': 128000,
                'url': streamUrl,
              },
            ],
          },
        };

    test('Pass 1 stays anonymous and succeeds on ANDROID_VR when probe is 206', () async {
      final fetchedIncludeCookies = <bool>[];
      var sawCookieHeader = false;
      var sawVisitorData = false;
      var sawRangeProbe = false;

      final mockHttp = MockClient((request) async {
        if (request.url.path.contains('/youtubei/v1/player')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final client = body['context']['client'] as Map<String, dynamic>;
          if (request.headers.containsKey('Cookie')) sawCookieHeader = true;
          if (client['visitorData'] == 'vd_anon_1') sawVisitorData = true;
          expect(client['clientName'], 'ANDROID_VR');
          return http.Response(
            jsonEncode(okPlayerJson('https://rr1.googlevideo.com/videoplayback?itag=251')),
            200,
          );
        }
        if (request.url.host == 'rr1.googlevideo.com') {
          if (request.headers['Range'] == 'bytes=0-1') sawRangeProbe = true;
          return http.Response('ab', 206);
        }
        return http.Response('not found', 404);
      });

      final provider = YouTubeMusicProvider(
        httpClient: mockHttp,
        poTokenFetcher: (videoId, {required includeCookies}) async {
          fetchedIncludeCookies.add(includeCookies);
          return const PoTokenBundle(
            gvsPoToken: 'gvs_tok_1',
            playerPoToken: 'player_tok_1',
            visitorData: 'vd_anon_1',
            cookie: 'SID=should_not_be_sent',
          );
        },
        poTokenInvalidator: () async {},
      );

      final tiers = await provider.resolveStreamTiers('dQw4w9WgXcQ');
      expect(fetchedIncludeCookies, [false]);
      expect(sawCookieHeader, isFalse);
      expect(sawVisitorData, isTrue);
      expect(sawRangeProbe, isTrue);
      expect(tiers.high.bitrate, 128);
      expect(tiers.high.codec, 'Opus');
      provider.dispose();
    });

    test('Falls through to MWEB with Web BotGuard PO Token and appends &pot=', () async {
      final clientOrder = <String>[];
      String? mwebPoToken;
      Uri? probedUri;

      final mockHttp = MockClient((request) async {
        if (request.url.path.contains('/youtubei/v1/player')) {
          final body = jsonDecode(request.body) as Map<String, dynamic>;
          final clientName = body['context']['client']['clientName'] as String;
          clientOrder.add(clientName);
          if (clientName == 'ANDROID_VR' || clientName == 'IOS') {
            return http.Response(
              jsonEncode({'playabilityStatus': {'status': 'LOGIN_REQUIRED'}}),
              200,
            );
          }
          if (clientName == 'MWEB') {
            mwebPoToken =
                body['serviceIntegrityDimensions']?['poToken'] as String?;
            return http.Response(
              jsonEncode(okPlayerJson('https://rr2.googlevideo.com/videoplayback?itag=251')),
              200,
            );
          }
        }
        if (request.url.host == 'rr2.googlevideo.com') {
          probedUri = request.url;
          return http.Response('ab', 206);
        }
        return http.Response('not found', 404);
      });

      final provider = YouTubeMusicProvider(
        httpClient: mockHttp,
        poTokenFetcher: (videoId, {required includeCookies}) async =>
            const PoTokenBundle(
          gvsPoToken: 'gvs_web_tok',
          playerPoToken: 'player_web_tok',
          visitorData: 'vd_web_1',
        ),
        poTokenInvalidator: () async {},
      );

      final tiers = await provider.resolveStreamTiers('dQw4w9WgXcQ');
      expect(clientOrder, ['ANDROID_VR', 'IOS', 'MWEB']);
      expect(mwebPoToken, 'player_web_tok');
      expect(probedUri?.queryParameters['pot'], 'gvs_web_tok');
      expect(tiers.high.url.queryParameters['pot'], 'gvs_web_tok');
      provider.dispose();
    });

    test('Escalates to Pass 2 with invalidatePoToken + cookies after 403 probe', () async {
      final fetchedIncludeCookies = <bool>[];
      var invalidations = 0;
      var sawRetryCookie = false;

      final mockHttp = MockClient((request) async {
        if (request.url.path.contains('/youtubei/v1/player')) {
          final hasCookie = (request.headers['Cookie'] ?? '').contains('SID=auth');
          if (hasCookie) sawRetryCookie = true;
          final url = hasCookie
              ? 'https://rr-ok.googlevideo.com/videoplayback?itag=251'
              : 'https://rr-403.googlevideo.com/videoplayback?itag=251';
          return http.Response(jsonEncode(okPlayerJson(url)), 200);
        }
        if (request.url.host == 'rr-403.googlevideo.com') {
          return http.Response('Forbidden', 403);
        }
        if (request.url.host == 'rr-ok.googlevideo.com') {
          return http.Response('ab', 206);
        }
        return http.Response('not found', 404);
      });

      final provider = YouTubeMusicProvider(
        httpClient: mockHttp,
        poTokenFetcher: (videoId, {required includeCookies}) async {
          fetchedIncludeCookies.add(includeCookies);
          return PoTokenBundle(
            gvsPoToken: includeCookies ? 'gvs_auth' : 'gvs_anon',
            playerPoToken: includeCookies ? 'player_auth' : 'player_anon',
            visitorData: 'vd_1',
            cookie: includeCookies ? 'SID=auth' : '',
          );
        },
        poTokenInvalidator: () async {
          invalidations++;
        },
      );

      final tiers = await provider.resolveStreamTiers('dQw4w9WgXcQ');
      expect(fetchedIncludeCookies, [false, true]);
      expect(invalidations, 1);
      expect(sawRetryCookie, isTrue);
      expect(tiers.high.url.host, 'rr-ok.googlevideo.com');
      provider.dispose();
    });
  });
}
