package com.pilipala.marcomovie;

import com.pilipala.catpaw.CatPawHost;
import com.pilipala.emby.CheckedScript;
import java.io.*;
import java.net.*;
import java.security.MessageDigest;
import java.util.*;
import org.json.JSONObject;

/** This process installs a fake URL handler; no socket and no third-party code is ever used. */
public final class TvCheckedScriptImportChecks {
    private static final String HTTPS = "https://";
    private static final String HOST = "fixture.test";
    private static final String INPUT =
            HTTPS + "sample:p%40ss+%3Aword@" + HOST + "/old/index.js.md5#omit";
    private static final String SECRET =
            "Basic "
                    + Base64.getEncoder()
                            .encodeToString(
                                    "sample:p@ss+:word"
                                            .getBytes(java.nio.charset.StandardCharsets.UTF_8));
    private static final String MD5_PATH = "/new/index.js.md5?v=a%2Bb";
    private static final String JS_PATH = "/new/index.js?v=a%2Bb";
    private static final String RULE = "module.exports = { home: function () {} };";
    private static final Queue<Reply> replies = new ArrayDeque<>();
    private static boolean authenticated = true;
    private static int checks;

    private static final class Reply {
        final String expectedPath;
        final int status;
        final String body;

        Reply(String path, int status, String body) {
            this.expectedPath = path;
            this.status = status;
            this.body = body;
        }
    }

    private static void expect(String path, int status, String body) {
        replies.add(new Reply(path, status, body));
    }

    private static void verify(boolean ok, String reason) {
        if (!ok) throw new AssertionError(reason);
        checks++;
    }

    private static final class Transport extends URLStreamHandler {
        protected URLConnection openConnection(URL url) {
            Reply expected = replies.remove();
            verify(
                    url.getUserInfo() == null
                            && url.getRef() == null
                            && HOST.equals(url.getHost())
                            && expected.expectedPath.equals(url.getFile()),
                    "unexpected origin, path or credentials");
            return new HttpURLConnection(url) {
                public void connect() {}

                public void disconnect() {}

                public boolean usingProxy() {
                    return false;
                }

                public int getResponseCode() {
                    verify(
                            !getInstanceFollowRedirects() && !getUseCaches(),
                            "implicit redirect/cache");
                    verify(
                            Objects.equals(
                                    authenticated ? SECRET : null,
                                    getRequestProperty("Authorization")),
                            "scoped Basic header");
                    return expected.status;
                }

                public String getHeaderField(String key) {
                    return "Location".equalsIgnoreCase(key) ? expected.body : null;
                }

                public InputStream getInputStream() throws IOException {
                    return new ByteArrayInputStream(expected.body.getBytes("UTF-8"));
                }
            };
        }
    }

    private static String digest(String body) throws Exception {
        StringBuilder out = new StringBuilder();
        for (byte b : MessageDigest.getInstance("MD5").digest(body.getBytes("UTF-8")))
            out.append(String.format(Locale.US, "%02x", b & 255));
        return out.toString();
    }

    private static void rejected(String address, String reason) throws Exception {
        try {
            SourceController.fetchImport(null, address);
            throw new AssertionError("bad input accepted");
        } catch (IOException e) {
            verify(
                    e.getMessage().contains(reason)
                            && !e.getMessage().contains("sample")
                            && !e.getMessage().contains(HOST)
                            && e.getCause() == null,
                    "unsafe or unexpected import failure");
            verify(replies.isEmpty(), "wrong number of requests");
        }
    }

    public static void main(String[] args) throws Exception {
        URL.setURLStreamHandlerFactory(
                protocol ->
                        "https".equals(protocol) || "http".equals(protocol)
                                ? new Transport()
                                : null);
        String typed = SubscriptionManager.parseImportSpecsStrict(INPUT).get(0).url;
        verify(
                SourceController.importOrigin(typed).isEmpty(),
                "persistence must not include checked script address");
        String hex = digest(RULE);
        for (String digest :
                new String[] {
                    hex,
                    "\ufeff" + hex.toUpperCase(Locale.US) + "\n",
                    hex + "  index.js",
                    hex + " *index.js",
                    "MD5 (index.js) = " + hex,
                    "{\"md5\":\"" + hex + "\",\"file\":\"index.js\"}",
                    "{\"file\":\"index.js\",\"checksum\":\"" + hex + "\"}"
                }) {
            expect("/old/index.js.md5", 302, "../new/index.js.md5?v=a%2Bb#drop");
            expect(MD5_PATH, 200, digest);
            expect(JS_PATH, 307, "https://fixture.test:443/actual.js");
            expect("/actual.js", 200, RULE);
            String raw = SourceController.fetchImport(null, typed);
            JSONObject site = new JSONObject(raw).getJSONArray("sites").getJSONObject(0);
            verify(
                    site.getString("api").equals("https://fixture.test:443/actual.js")
                            && site.getJSONObject("ext").getString("_mm_entrySource").equals(RULE)
                            && !raw.contains("sample")
                            && !raw.contains("Basic "),
                    "sanitized checked source");
            verify(replies.isEmpty(), "unconsumed fetches");
        }
        String service =
                "global.catServerFactory(handler);module.exports = { start: launch };/*"
                        + new String(new char[6600000]).replace('\0', ' ')
                        + "*/";
        expect("/old/index.js.md5", 308, MD5_PATH);
        expect(MD5_PATH, 200, digest(service));
        expect(JS_PATH, 200, service);
        CheckedScript bundle = CheckedScript.read(typed);
        verify(
                CatPawHost.isBundle(bundle.code) && bundle.base.equals(HTTPS + HOST + JS_PATH),
                "large service without port marker");
        verify(
                CatPawHost.isBundle("catServerFactory catDartServerPort")
                        && CatPawHost.isBundle("exports.start = launch; catServerFactory()")
                        && CatPawHost.isBundle("module.exports.start = launch; catServerFactory()")
                        && !CatPawHost.isBundle("catServerFactory()")
                        && !CatPawHost.isBundle("exports.start = launch;"),
                "bundle marker guard");
        for (String bad :
                new String[] {
                    "http://fixture.test/index.js.md5",
                    "https://other.test/index.js.md5",
                    "//fixture.test:8443/index.js.md5",
                    HTTPS + "sample:other@fixture.test/index.js.md5"
                }) {
            expect("/old/index.js.md5", 302, bad);
            rejected(typed, "HTTPS");
        }
        expect("/old/index.js.md5", 200, hex);
        expect("/old/index.js", 303, "https://other.test/script.js");
        rejected(typed, "HTTPS");
        for (int i = 0; i < 5; i++) expect("/old/index.js.md5", 301, "index.js.md5");
        rejected(typed, "次数");
        for (String bad :
                new String[] {
                    hex + "  another.js",
                    hex + "\n" + hex,
                    "{\"md5\":\"" + hex + "\",\"md5\":\"" + hex + "\"}",
                    "<html>Invalid</html>"
                }) {
            expect("/old/index.js.md5", 200, bad);
            rejected(typed, "MD5");
        }
        expect("/old/index.js.md5", 200, hex);
        expect("/old/index.js", 200, RULE + "x");
        rejected(typed, "校验不一致");
        expect("/old/index.js.md5", 401, "");
        rejected(typed, "401");
        rejected(typed.replace(HTTPS, "http://"), "HTTPS");
        rejected(typed.replace("sample:", "sample%3Aid:"), "格式");
        rejected(typed.replace("sample:", "sample%ZZ:"), "读取失败");
        authenticated = false;
        expect("/old/index.js.md5", 200, hex);
        expect("/old/index.js", 200, RULE);
        verify(
                CheckedScript.read("http://fixture.test/old/index.js.md5").code.equals(RULE),
                "anonymous nonredirecting HTTP");
        verify(replies.isEmpty(), "unexpected pending requests");
        System.out.println("PASS TV checked script import: " + checks + " assertions");
    }
}
