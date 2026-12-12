package com.pilipala.marcomovie;

import android.content.Context;
import com.pilipala.catpaw.CatPawHost;
import java.io.ByteArrayInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.lang.reflect.Field;
import java.net.HttpURLConnection;
import java.net.Proxy;
import java.net.URL;
import java.net.URLConnection;
import java.net.URLStreamHandler;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.MessageDigest;
import java.util.ArrayList;
import java.util.Base64;
import java.util.List;
import org.json.JSONObject;

/** Only synthetic, inert bytes. The HTTP and loopback handlers never open a socket or run JS. */
public final class MobileCatPawImportChecks {
    private static final String BUNDLE =
            "const catServerFactory = {}; module.exports = { start: () => {} };";
    private static final String RULE = "module.exports = { home: () => ({}) };";
    private static final String HOST = "bundle.test";
    private static final String BASE = "https://" + HOST;
    private static final String AUTH =
            "Basic "
                    + Base64.getEncoder()
                            .encodeToString(
                                    "fixture+p:demo@value".getBytes(StandardCharsets.UTF_8));
    private static final String ENTRY =
            "https://" + "fixture%2Bp:demo%40value" + "@" + HOST + "/s/index.js.md5";
    private static final List<String> calls = new ArrayList<>();
    private static int checks;
    private static String hash, md5, ruleMd5;

    private static void check(boolean ok, String message) {
        if (!ok) throw new AssertionError(message);
        checks++;
    }

    private static String digest(String algorithm, String value) throws Exception {
        byte[] bytes =
                MessageDigest.getInstance(algorithm).digest(value.getBytes(StandardCharsets.UTF_8));
        StringBuilder hex = new StringBuilder();
        for (byte b : bytes) hex.append(String.format(java.util.Locale.ROOT, "%02x", b & 255));
        return hex.toString();
    }

    private static final class Fixture extends HttpURLConnection {
        String body = "";
        String location;

        Fixture(URL u) {
            super(u);
            check(
                    u.getUserInfo() == null && u.getRef() == null,
                    "no plaintext credentials in transport URL");
            calls.add(u.getFile());
        }

        @Override
        public void disconnect() {}

        @Override
        public void connect() {}

        @Override
        public boolean usingProxy() {
            return false;
        }

        @Override
        public int getResponseCode() {
            check(!getInstanceFollowRedirects(), "no implicit redirect forwarding");
            String path = url.getPath();
            if ("127.0.0.1".equals(url.getHost())) {
                check(
                        getRequestProperty("Authorization") == null,
                        "no Basic sent to local runtime");
                check(path.equals("/local/" + hash + "/t4"), "only verified bundle is installed");
                body =
                        "{\"sites\":[{\"name\":\"Synthetic\",\"key\":\"fixture\",\"api\":\"catpaw://"
                                + hash
                                + "/api/video\"}]}";
                return 200;
            }
            check(
                    HOST.equals(url.getHost()) && "https".equals(url.getProtocol()),
                    "only original authority");
            if (path.startsWith("/rule.")) {
                check(
                        getRequestProperty("Authorization") == null,
                        "no authorization cached on later import");
                body = path.endsWith(".md5") ? ruleMd5 : RULE;
                return 200;
            }
            check(
                    AUTH.equals(getRequestProperty("Authorization")),
                    "auth scoped to explicit source");
            if (path.equals("/s/index.js.md5")) {
                location = "/real/index.js.md5";
                return 302;
            }
            if (path.equals("/real/index.js.md5")) body = "MD5 (index.js) = " + md5 + "\n";
            else if (path.equals("/real/index.js")) body = BUNDLE;
            else if (path.equals("/broken/index.js.md5")) body = ruleMd5;
            else if (path.equals("/broken/index.js")) body = BUNDLE;
            else if (path.equals("/foreign/index.js.md5")) {
                location = "https://elsewhere.test/index.js.md5";
                return 302;
            } else if (path.equals("/denied/index.js.md5")) return 401;
            else throw new AssertionError("unexpected fetch");
            return 200;
        }

        @Override
        public String getHeaderField(String name) {
            return "Location".equalsIgnoreCase(name) ? location : null;
        }

        @Override
        public InputStream getInputStream() {
            return new ByteArrayInputStream(body.getBytes(StandardCharsets.UTF_8));
        }
    }

    private static void reject(Context context, String url, int requests) throws Exception {
        calls.clear();
        try {
            SourceController.fetchImport(context, url);
            throw new AssertionError("expected rejected import");
        } catch (IOException expected) {
            String message = expected.toString();
            check(
                    !message.contains(url)
                            && !message.contains(HOST)
                            && expected.getCause() == null
                            && !message.contains("fixture")
                            && !message.contains("demo")
                            && !message.contains(AUTH),
                    "error must not include userinfo or auth");
        }
        check(calls.size() == requests, "no request beyond rejection");
    }

    public static void main(String[] args) throws Exception {
        URL.setURLStreamHandlerFactory(
                protocol -> {
                    if (!"https".equals(protocol) && !"http".equals(protocol)) return null;
                    return new URLStreamHandler() {
                        @Override
                        protected URLConnection openConnection(URL url) {
                            return new Fixture(url);
                        }

                        @Override
                        protected URLConnection openConnection(URL url, Proxy p) {
                            return new Fixture(url);
                        }
                    };
                });
        hash = digest("SHA-256", BUNDLE);
        md5 = digest("MD5", BUNDLE);
        ruleMd5 = digest("MD5", RULE);
        Field endpoint = CatPawHost.class.getDeclaredField("endpoint");
        endpoint.setAccessible(true);
        endpoint.set(null, "http://127.0.0.1:9444/local");
        Context context = Context.class.getDeclaredConstructor().newInstance();

        check(
                "脚本源链接".equals(UiWidgets.classifyImportCandidate(ENTRY + "?name=other.zip")),
                "checked script path takes precedence over suffixes in query");
        check(
                "地址已隐藏".equals(UiWidgets.importPreview(ENTRY)),
                "credentialed URL not shown in clipboard preview");
        check(
                UiWidgets.importPreview(BASE + "/normal.json").equals(BASE + "/normal.json"),
                "ordinary URL preview unchanged");
        String scriptUrl = Cms.normalizeHttp(ENTRY + "#private");
        String config = SourceController.fetchImport(context, scriptUrl);
        String origin = SourceController.importOrigin(scriptUrl);
        check(origin.isEmpty(), "do not remember authenticated URL");
        check(
                calls.size() == 4 && calls.get(2).equals("/real/index.js"),
                "script follows final digest directory");
        check(
                !config.contains("demo") && !config.contains(HOST) && !config.contains(AUTH),
                "no auth persisted");
        Cms.Config parsed = Cms.parseConfig(config, origin);
        check(
                parsed.sites.size() == 1
                        && parsed.sites.get(0).api.equals("catpaw://" + hash + "/api/video"),
                "mobile import produces local CatPaw route");
        Path installed =
                context.getFilesDir().toPath().resolve("catpaw").resolve(hash).resolve("index.cjs");
        check(
                java.util.Arrays.equals(
                        Files.readAllBytes(installed), BUNDLE.getBytes(StandardCharsets.UTF_8)),
                "only verified payload staged");
        String plain = SourceController.fetchImport(context, BASE + "/rule.js.md5");
        check(
                new JSONObject(plain)
                        .getJSONArray("sites")
                        .getJSONObject(0)
                        .getString("api")
                        .equals(BASE + "/rule.js"),
                "plain checked scripts stay on JS route");
        check(
                SourceController.importOrigin(BASE + "/config.json").equals(BASE + "/config.json"),
                "normal subscription retains origin");

        reject(context, ENTRY.replace("/s/", "/broken/"), 2);
        reject(context, ENTRY.replace("/s/", "/foreign/"), 1);
        reject(context, ENTRY.replace("/s/", "/denied/"), 1);
        reject(context, ENTRY.replace("https:", "http:"), 0);
        System.out.println("PASS mobile CatPaw authenticated import: " + checks + " checks");
    }
}
