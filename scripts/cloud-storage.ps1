[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$ArkCloudClientSource = @'
using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Xml;

public class ArkCloudObject
{
    public string Key { get; set; }
    public long Size { get; set; }
    public string LastModified { get; set; }
}

public static class ArkCloudClient
{
    private const string EmptyPayloadHash = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855";
    private const int BufferSize = 81920;

    static ArkCloudClient()
    {
        try
        {
            ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12;
        }
        catch { }
    }

    public static string AwsUriEncode(string value, bool encodeSlash)
    {
        if (string.IsNullOrEmpty(value)) return string.Empty;
        StringBuilder sb = new StringBuilder();
        byte[] bytes = Encoding.UTF8.GetBytes(value);
        for (int i = 0; i < bytes.Length; i++)
        {
            byte b = bytes[i];
            bool isUnreserved = (b >= 'A' && b <= 'Z') ||
                                (b >= 'a' && b <= 'z') ||
                                (b >= '0' && b <= '9') ||
                                b == '_' || b == '-' || b == '~' || b == '.';
            if (isUnreserved)
            {
                sb.Append((char)b);
            }
            else if (b == '/' && !encodeSlash)
            {
                sb.Append('/');
            }
            else
            {
                sb.Append('%');
                sb.Append(b.ToString("X2", CultureInfo.InvariantCulture));
            }
        }
        return sb.ToString();
    }

    private static string ToHexLower(byte[] bytes)
    {
        StringBuilder sb = new StringBuilder(bytes.Length * 2);
        for (int i = 0; i < bytes.Length; i++)
        {
            sb.Append(bytes[i].ToString("x2", CultureInfo.InvariantCulture));
        }
        return sb.ToString();
    }

    private static string Sha256BytesHex(byte[] data)
    {
        using (SHA256 sha = SHA256.Create())
        {
            return ToHexLower(sha.ComputeHash(data));
        }
    }

    private static string Sha256StringHex(string text)
    {
        if (string.IsNullOrEmpty(text)) return EmptyPayloadHash;
        return Sha256BytesHex(Encoding.UTF8.GetBytes(text));
    }

    private static string Sha256FileHex(string localPath)
    {
        using (SHA256 sha = SHA256.Create())
        using (FileStream fs = new FileStream(localPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite, BufferSize))
        {
            byte[] buffer = new byte[BufferSize];
            int read;
            while ((read = fs.Read(buffer, 0, buffer.Length)) > 0)
            {
                sha.TransformBlock(buffer, 0, read, null, 0);
            }
            sha.TransformFinalBlock(new byte[0], 0, 0);
            return ToHexLower(sha.Hash);
        }
    }

    private static byte[] HmacSha256(byte[] key, string data)
    {
        using (HMACSHA256 hmac = new HMACSHA256(key))
        {
            return hmac.ComputeHash(Encoding.UTF8.GetBytes(data));
        }
    }

    private static byte[] GetSignatureKey(string secretKey, string dateStamp, string region, string service)
    {
        byte[] kSecret = Encoding.UTF8.GetBytes("AWS4" + secretKey);
        byte[] kDate = HmacSha256(kSecret, dateStamp);
        byte[] kRegion = HmacSha256(kDate, region);
        byte[] kService = HmacSha256(kRegion, service);
        return HmacSha256(kService, "aws4_request");
    }

    private static string ReadErrorBody(WebException ex)
    {
        try
        {
            if (ex.Response != null)
            {
                using (Stream s = ex.Response.GetResponseStream())
                {
                    if (s != null)
                    {
                        using (StreamReader sr = new StreamReader(s, Encoding.UTF8))
                        {
                            string body = sr.ReadToEnd();
                            if (!string.IsNullOrWhiteSpace(body))
                            {
                                if (body.Length > 600) body = body.Substring(0, 600);
                                return body;
                            }
                        }
                    }
                }
            }
        }
        catch { }
        return ex.Message;
    }

    private static int GetHttpStatus(WebException ex)
    {
        HttpWebResponse resp = ex.Response as HttpWebResponse;
        return resp != null ? (int)resp.StatusCode : 0;
    }

    private static void NormalizeS3Endpoint(string endpoint, out string scheme, out string hostPort, out string basePath)
    {
        string raw = (endpoint ?? string.Empty).Trim();
        if (raw.StartsWith("http://", StringComparison.OrdinalIgnoreCase))
        {
            scheme = "http";
            raw = raw.Substring(7);
        }
        else if (raw.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
        {
            scheme = "https";
            raw = raw.Substring(8);
        }
        else
        {
            scheme = "https";
        }

        int slashIdx = raw.IndexOf('/');
        if (slashIdx >= 0)
        {
            hostPort = raw.Substring(0, slashIdx).Trim();
            basePath = "/" + raw.Substring(slashIdx + 1).Trim('/');
            if (basePath == "/") basePath = string.Empty;
        }
        else
        {
            hostPort = raw.Trim();
            basePath = string.Empty;
        }

        if (string.IsNullOrEmpty(hostPort))
        {
            throw new ArgumentException("S3 endpoint cannot be empty.");
        }
    }

    private static HttpWebRequest CreateSignedS3Request(
        string method,
        string endpoint,
        string bucket,
        string region,
        string accessKey,
        string secretKey,
        string objectKey,
        List<KeyValuePair<string, string>> queryParams,
        string payloadHash,
        string contentType,
        long contentLength,
        bool useVirtualHost,
        int timeoutMs)
    {
        string scheme;
        string hostPort;
        string basePath;
        NormalizeS3Endpoint(endpoint, out scheme, out hostPort, out basePath);

        string cleanBucket = (bucket ?? string.Empty).Trim().Trim('/');
        string cleanKey = (objectKey ?? string.Empty).TrimStart('/');
        string effectiveRegion = string.IsNullOrWhiteSpace(region) ? "auto" : region.Trim();

        string requestHost = hostPort;
        string rawPath;
        if (useVirtualHost && !string.IsNullOrEmpty(cleanBucket))
        {
            requestHost = cleanBucket + "." + hostPort;
            rawPath = basePath + "/" + cleanKey;
        }
        else
        {
            if (!string.IsNullOrEmpty(cleanBucket))
            {
                rawPath = basePath + "/" + cleanBucket;
                if (!string.IsNullOrEmpty(cleanKey))
                {
                    rawPath += "/" + cleanKey;
                }
            }
            else
            {
                rawPath = basePath + "/" + cleanKey;
            }
        }

        if (string.IsNullOrEmpty(rawPath)) rawPath = "/";
        if (!rawPath.StartsWith("/")) rawPath = "/" + rawPath;
        string canonicalUri = AwsUriEncode(rawPath, false);

        List<KeyValuePair<string, string>> encodedParams = new List<KeyValuePair<string, string>>();
        if (queryParams != null)
        {
            for (int i = 0; i < queryParams.Count; i++)
            {
                encodedParams.Add(new KeyValuePair<string, string>(
                    AwsUriEncode(queryParams[i].Key, true),
                    AwsUriEncode(queryParams[i].Value ?? string.Empty, true)));
            }
            encodedParams.Sort((a, b) =>
            {
                int cmp = string.CompareOrdinal(a.Key, b.Key);
                if (cmp != 0) return cmp;
                return string.CompareOrdinal(a.Value, b.Value);
            });
        }

        StringBuilder canonicalQuerySb = new StringBuilder();
        for (int i = 0; i < encodedParams.Count; i++)
        {
            if (i > 0) canonicalQuerySb.Append('&');
            canonicalQuerySb.Append(encodedParams[i].Key);
            canonicalQuerySb.Append('=');
            canonicalQuerySb.Append(encodedParams[i].Value);
        }
        string canonicalQuery = canonicalQuerySb.ToString();

        string url = scheme + "://" + requestHost + canonicalUri + (canonicalQuery.Length > 0 ? "?" + canonicalQuery : string.Empty);

        DateTime utcNow = DateTime.UtcNow;
        string amzDate = utcNow.ToString("yyyyMMdd'T'HHmmss'Z'", CultureInfo.InvariantCulture);
        string dateStamp = utcNow.ToString("yyyyMMdd", CultureInfo.InvariantCulture);

        string hostHeader = requestHost;
        if ((scheme == "https" && requestHost.EndsWith(":443", StringComparison.Ordinal)) ||
            (scheme == "http" && requestHost.EndsWith(":80", StringComparison.Ordinal)))
        {
            hostHeader = requestHost.Substring(0, requestHost.LastIndexOf(':'));
        }

        string canonicalHeaders = "host:" + hostHeader + "\n" +
                                  "x-amz-content-sha256:" + payloadHash + "\n" +
                                  "x-amz-date:" + amzDate + "\n";
        string signedHeaders = "host;x-amz-content-sha256;x-amz-date";

        string canonicalRequest = method.ToUpperInvariant() + "\n" +
                                  canonicalUri + "\n" +
                                  canonicalQuery + "\n" +
                                  canonicalHeaders + "\n" +
                                  signedHeaders + "\n" +
                                  payloadHash;

        string credentialScope = dateStamp + "/" + effectiveRegion + "/s3/aws4_request";
        string stringToSign = "AWS4-HMAC-SHA256\n" +
                              amzDate + "\n" +
                              credentialScope + "\n" +
                              Sha256StringHex(canonicalRequest);

        byte[] signingKey = GetSignatureKey(secretKey, dateStamp, effectiveRegion, "s3");
        string signature = ToHexLower(HmacSha256(signingKey, stringToSign));

        string authHeader = "AWS4-HMAC-SHA256 Credential=" + accessKey + "/" + credentialScope +
                            ", SignedHeaders=" + signedHeaders +
                            ", Signature=" + signature;

        HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
        req.Method = method.ToUpperInvariant();
        req.Timeout = timeoutMs;
        req.ReadWriteTimeout = timeoutMs;
        req.Host = hostHeader;
        req.Headers.Add("x-amz-date", amzDate);
        req.Headers.Add("x-amz-content-sha256", payloadHash);
        req.Headers.Add("Authorization", authHeader);
        if (!string.IsNullOrEmpty(contentType))
        {
            req.ContentType = contentType;
        }
        if (contentLength >= 0 && (req.Method == "PUT" || req.Method == "POST"))
        {
            req.ContentLength = contentLength;
            req.AllowWriteStreamBuffering = false;
        }
        return req;
    }

    public static void UploadFile(string endpoint, string bucket, string region, string accessKey, string secretKey, string objectKey, string localPath, string contentType, bool useVirtualHost)
    {
        FileInfo fi = new FileInfo(localPath);
        if (!fi.Exists) throw new FileNotFoundException("Local file not found", localPath);
        string payloadHash = Sha256FileHex(localPath);
        HttpWebRequest req = CreateSignedS3Request("PUT", endpoint, bucket, region, accessKey, secretKey, objectKey, null, payloadHash, string.IsNullOrEmpty(contentType) ? "application/octet-stream" : contentType, fi.Length, useVirtualHost, 600000);
        try
        {
            using (FileStream fs = new FileStream(localPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite, BufferSize))
            using (Stream rs = req.GetRequestStream())
            {
                byte[] buffer = new byte[BufferSize];
                int read;
                while ((read = fs.Read(buffer, 0, buffer.Length)) > 0)
                {
                    rs.Write(buffer, 0, read);
                }
            }
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
            {
                // Completed
            }
        }
        catch (WebException ex)
        {
            throw new IOException("S3 UploadFile failed (" + GetHttpStatus(ex) + "): " + ReadErrorBody(ex), ex);
        }
    }

    public static void UploadString(string endpoint, string bucket, string region, string accessKey, string secretKey, string objectKey, string content, string contentType, bool useVirtualHost)
    {
        byte[] bytes = Encoding.UTF8.GetBytes(content ?? string.Empty);
        string payloadHash = Sha256BytesHex(bytes);
        HttpWebRequest req = CreateSignedS3Request("PUT", endpoint, bucket, region, accessKey, secretKey, objectKey, null, payloadHash, string.IsNullOrEmpty(contentType) ? "application/json; charset=utf-8" : contentType, bytes.Length, useVirtualHost, 60000);
        try
        {
            using (Stream rs = req.GetRequestStream())
            {
                rs.Write(bytes, 0, bytes.Length);
            }
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
            {
                // Completed
            }
        }
        catch (WebException ex)
        {
            throw new IOException("S3 UploadString failed (" + GetHttpStatus(ex) + "): " + ReadErrorBody(ex), ex);
        }
    }

    public static bool DownloadFile(string endpoint, string bucket, string region, string accessKey, string secretKey, string objectKey, string localPath, bool useVirtualHost)
    {
        HttpWebRequest req = CreateSignedS3Request("GET", endpoint, bucket, region, accessKey, secretKey, objectKey, null, EmptyPayloadHash, null, -1, useVirtualHost, 600000);
        string dir = Path.GetDirectoryName(localPath);
        if (!string.IsNullOrEmpty(dir) && !Directory.Exists(dir))
        {
            Directory.CreateDirectory(dir);
        }
        string partPath = localPath + ".part";
        try
        {
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
            using (Stream s = resp.GetResponseStream())
            using (FileStream fs = new FileStream(partPath, FileMode.Create, FileAccess.Write, FileShare.None, BufferSize))
            {
                byte[] buffer = new byte[BufferSize];
                int read;
                while ((read = s.Read(buffer, 0, buffer.Length)) > 0)
                {
                    fs.Write(buffer, 0, read);
                }
            }
            if (File.Exists(localPath)) File.Delete(localPath);
            File.Move(partPath, localPath);
            return true;
        }
        catch (WebException ex)
        {
            if (File.Exists(partPath)) { try { File.Delete(partPath); } catch { } }
            if (GetHttpStatus(ex) == 404) return false;
            throw new IOException("S3 DownloadFile failed (" + GetHttpStatus(ex) + "): " + ReadErrorBody(ex), ex);
        }
    }

    public static string DownloadString(string endpoint, string bucket, string region, string accessKey, string secretKey, string objectKey, bool useVirtualHost)
    {
        HttpWebRequest req = CreateSignedS3Request("GET", endpoint, bucket, region, accessKey, secretKey, objectKey, null, EmptyPayloadHash, null, -1, useVirtualHost, 60000);
        try
        {
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
            using (Stream s = resp.GetResponseStream())
            using (StreamReader sr = new StreamReader(s, Encoding.UTF8))
            {
                return sr.ReadToEnd();
            }
        }
        catch (WebException ex)
        {
            if (GetHttpStatus(ex) == 404) return null;
            throw new IOException("S3 DownloadString failed (" + GetHttpStatus(ex) + "): " + ReadErrorBody(ex), ex);
        }
    }

    public static void DeleteObject(string endpoint, string bucket, string region, string accessKey, string secretKey, string objectKey, bool useVirtualHost)
    {
        HttpWebRequest req = CreateSignedS3Request("DELETE", endpoint, bucket, region, accessKey, secretKey, objectKey, null, EmptyPayloadHash, null, -1, useVirtualHost, 60000);
        try
        {
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
            {
                // Completed
            }
        }
        catch (WebException ex)
        {
            if (GetHttpStatus(ex) == 404) return;
            throw new IOException("S3 DeleteObject failed (" + GetHttpStatus(ex) + "): " + ReadErrorBody(ex), ex);
        }
    }

    public static List<ArkCloudObject> ListObjects(string endpoint, string bucket, string region, string accessKey, string secretKey, string prefix, bool useVirtualHost)
    {
        List<ArkCloudObject> results = new List<ArkCloudObject>();
        string continuationToken = null;
        string cleanPrefix = (prefix ?? string.Empty).TrimStart('/');

        for (int page = 0; page < 100; page++)
        {
            List<KeyValuePair<string, string>> qp = new List<KeyValuePair<string, string>>();
            qp.Add(new KeyValuePair<string, string>("list-type", "2"));
            if (!string.IsNullOrEmpty(cleanPrefix))
            {
                qp.Add(new KeyValuePair<string, string>("prefix", cleanPrefix));
            }
            if (!string.IsNullOrEmpty(continuationToken))
            {
                qp.Add(new KeyValuePair<string, string>("continuation-token", continuationToken));
            }

            HttpWebRequest req = CreateSignedS3Request("GET", endpoint, bucket, region, accessKey, secretKey, string.Empty, qp, EmptyPayloadHash, null, -1, useVirtualHost, 60000);
            string xmlText;
            try
            {
                using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
                using (Stream s = resp.GetResponseStream())
                using (StreamReader sr = new StreamReader(s, Encoding.UTF8))
                {
                    xmlText = sr.ReadToEnd();
                }
            }
            catch (WebException ex)
            {
                throw new IOException("S3 ListObjects failed (" + GetHttpStatus(ex) + "): " + ReadErrorBody(ex), ex);
            }

            XmlDocument doc = new XmlDocument();
            doc.LoadXml(xmlText);

            bool isTruncated = false;
            string nextToken = null;

            XmlNode root = doc.DocumentElement;
            if (root != null)
            {
                foreach (XmlNode child in root.ChildNodes)
                {
                    if (child.LocalName == "Contents")
                    {
                        ArkCloudObject obj = new ArkCloudObject();
                        foreach (XmlNode field in child.ChildNodes)
                        {
                            if (field.LocalName == "Key") obj.Key = field.InnerText;
                            else if (field.LocalName == "Size")
                            {
                                long sz = 0;
                                long.TryParse(field.InnerText, NumberStyles.Integer, CultureInfo.InvariantCulture, out sz);
                                obj.Size = sz;
                            }
                            else if (field.LocalName == "LastModified") obj.LastModified = field.InnerText;
                        }
                        if (!string.IsNullOrEmpty(obj.Key))
                        {
                            results.Add(obj);
                        }
                    }
                    else if (child.LocalName == "IsTruncated")
                    {
                        isTruncated = string.Equals(child.InnerText, "true", StringComparison.OrdinalIgnoreCase);
                    }
                    else if (child.LocalName == "NextContinuationToken")
                    {
                        nextToken = child.InnerText;
                    }
                }
            }

            if (!isTruncated || string.IsNullOrEmpty(nextToken)) break;
            continuationToken = nextToken;
        }

        return results;
    }

    // ==================== WebDAV Client (RFC 4918, Basic Auth) ====================

    private static string BuildWebDavUrl(string baseUrl, string relativeKey)
    {
        string b = (baseUrl ?? string.Empty).Trim().TrimEnd('/');
        if (!b.StartsWith("http://", StringComparison.OrdinalIgnoreCase) && !b.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
        {
            b = "https://" + b;
        }
        string rel = (relativeKey ?? string.Empty).TrimStart('/');
        if (string.IsNullOrEmpty(rel)) return b + "/";
        string[] segs = rel.Split(new char[] { '/' }, StringSplitOptions.RemoveEmptyEntries);
        StringBuilder sb = new StringBuilder(b);
        for (int i = 0; i < segs.Length; i++)
        {
            sb.Append('/');
            sb.Append(AwsUriEncode(segs[i], true));
        }
        return sb.ToString();
    }

    private static HttpWebRequest CreateWebDavRequest(string method, string url, string user, string secret, int timeoutMs)
    {
        HttpWebRequest req = (HttpWebRequest)WebRequest.Create(url);
        req.Method = method;
        req.Timeout = timeoutMs;
        req.ReadWriteTimeout = timeoutMs;
        string creds = Convert.ToBase64String(Encoding.UTF8.GetBytes((user ?? string.Empty) + ":" + (secret ?? string.Empty)));
        req.Headers.Add("Authorization", "Basic " + creds);
        return req;
    }

    public static void EnsureWebDavDirectories(string baseUrl, string user, string secret, string relativeKey)
    {
        string rel = (relativeKey ?? string.Empty).TrimStart('/');
        string[] segs = rel.Split(new char[] { '/' }, StringSplitOptions.RemoveEmptyEntries);
        if (segs.Length <= 1) return;
        StringBuilder pathSoFar = new StringBuilder();
        for (int i = 0; i < segs.Length - 1; i++)
        {
            if (i > 0) pathSoFar.Append('/');
            pathSoFar.Append(segs[i]);
            string dirUrl = BuildWebDavUrl(baseUrl, pathSoFar.ToString()).TrimEnd('/') + "/";
            HttpWebRequest req = CreateWebDavRequest("MKCOL", dirUrl, user, secret, 30000);
            try
            {
                using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse()) { }
            }
            catch (WebException ex)
            {
                int code = GetHttpStatus(ex);
                if (code == 405 || code == 301 || code == 302 || code == 409) continue;
                throw new IOException("WebDAV MKCOL failed (" + code + ") for " + dirUrl + ": " + ReadErrorBody(ex), ex);
            }
        }
    }

    public static void WebDavUploadFile(string baseUrl, string user, string secret, string relativeKey, string localPath, string contentType)
    {
        FileInfo fi = new FileInfo(localPath);
        if (!fi.Exists) throw new FileNotFoundException("Local file not found", localPath);
        EnsureWebDavDirectories(baseUrl, user, secret, relativeKey);
        string url = BuildWebDavUrl(baseUrl, relativeKey);
        HttpWebRequest req = CreateWebDavRequest("PUT", url, user, secret, 600000);
        req.ContentType = string.IsNullOrEmpty(contentType) ? "application/octet-stream" : contentType;
        req.ContentLength = fi.Length;
        req.AllowWriteStreamBuffering = false;
        try
        {
            using (FileStream fs = new FileStream(localPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite, BufferSize))
            using (Stream rs = req.GetRequestStream())
            {
                byte[] buffer = new byte[BufferSize];
                int read;
                while ((read = fs.Read(buffer, 0, buffer.Length)) > 0)
                {
                    rs.Write(buffer, 0, read);
                }
            }
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse()) { }
        }
        catch (WebException ex)
        {
            throw new IOException("WebDAV UploadFile failed (" + GetHttpStatus(ex) + "): " + ReadErrorBody(ex), ex);
        }
    }

    public static void WebDavUploadString(string baseUrl, string user, string secret, string relativeKey, string content, string contentType)
    {
        EnsureWebDavDirectories(baseUrl, user, secret, relativeKey);
        string url = BuildWebDavUrl(baseUrl, relativeKey);
        byte[] bytes = Encoding.UTF8.GetBytes(content ?? string.Empty);
        HttpWebRequest req = CreateWebDavRequest("PUT", url, user, secret, 60000);
        req.ContentType = string.IsNullOrEmpty(contentType) ? "application/json; charset=utf-8" : contentType;
        req.ContentLength = bytes.Length;
        try
        {
            using (Stream rs = req.GetRequestStream())
            {
                rs.Write(bytes, 0, bytes.Length);
            }
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse()) { }
        }
        catch (WebException ex)
        {
            throw new IOException("WebDAV UploadString failed (" + GetHttpStatus(ex) + "): " + ReadErrorBody(ex), ex);
        }
    }

    public static bool WebDavDownloadFile(string baseUrl, string user, string secret, string relativeKey, string localPath)
    {
        string url = BuildWebDavUrl(baseUrl, relativeKey);
        HttpWebRequest req = CreateWebDavRequest("GET", url, user, secret, 600000);
        string dir = Path.GetDirectoryName(localPath);
        if (!string.IsNullOrEmpty(dir) && !Directory.Exists(dir)) Directory.CreateDirectory(dir);
        string partPath = localPath + ".part";
        try
        {
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
            using (Stream s = resp.GetResponseStream())
            using (FileStream fs = new FileStream(partPath, FileMode.Create, FileAccess.Write, FileShare.None, BufferSize))
            {
                byte[] buffer = new byte[BufferSize];
                int read;
                while ((read = s.Read(buffer, 0, buffer.Length)) > 0)
                {
                    fs.Write(buffer, 0, read);
                }
            }
            if (File.Exists(localPath)) File.Delete(localPath);
            File.Move(partPath, localPath);
            return true;
        }
        catch (WebException ex)
        {
            if (File.Exists(partPath)) { try { File.Delete(partPath); } catch { } }
            if (GetHttpStatus(ex) == 404) return false;
            throw new IOException("WebDAV DownloadFile failed (" + GetHttpStatus(ex) + "): " + ReadErrorBody(ex), ex);
        }
    }

    public static string WebDavDownloadString(string baseUrl, string user, string secret, string relativeKey)
    {
        string url = BuildWebDavUrl(baseUrl, relativeKey);
        HttpWebRequest req = CreateWebDavRequest("GET", url, user, secret, 60000);
        try
        {
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
            using (Stream s = resp.GetResponseStream())
            using (StreamReader sr = new StreamReader(s, Encoding.UTF8))
            {
                return sr.ReadToEnd();
            }
        }
        catch (WebException ex)
        {
            if (GetHttpStatus(ex) == 404) return null;
            throw new IOException("WebDAV DownloadString failed (" + GetHttpStatus(ex) + "): " + ReadErrorBody(ex), ex);
        }
    }

    public static void WebDavDelete(string baseUrl, string user, string secret, string relativeKey)
    {
        string url = BuildWebDavUrl(baseUrl, relativeKey);
        HttpWebRequest req = CreateWebDavRequest("DELETE", url, user, secret, 60000);
        try
        {
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse()) { }
        }
        catch (WebException ex)
        {
            if (GetHttpStatus(ex) == 404) return;
            throw new IOException("WebDAV Delete failed (" + GetHttpStatus(ex) + "): " + ReadErrorBody(ex), ex);
        }
    }

    private static string ExtractRelativeFromHref(string baseUrl, string href)
    {
        string b = (baseUrl ?? string.Empty).Trim().TrimEnd('/');
        if (!b.StartsWith("http://", StringComparison.OrdinalIgnoreCase) && !b.StartsWith("https://", StringComparison.OrdinalIgnoreCase))
        {
            b = "https://" + b;
        }
        Uri baseUri = new Uri(b + "/");
        string basePath = Uri.UnescapeDataString(baseUri.AbsolutePath).TrimEnd('/');
        string decodedHref;
        Uri hrefUri;
        if (Uri.TryCreate(href, UriKind.Absolute, out hrefUri))
        {
            decodedHref = Uri.UnescapeDataString(hrefUri.AbsolutePath);
        }
        else
        {
            decodedHref = Uri.UnescapeDataString(href ?? string.Empty);
        }
        if (basePath.Length > 0 && decodedHref.StartsWith(basePath, StringComparison.OrdinalIgnoreCase))
        {
            decodedHref = decodedHref.Substring(basePath.Length);
        }
        return decodedHref.TrimStart('/');
    }

    private static List<ArkCloudObject> WebDavPropfind(string baseUrl, string user, string secret, string relativePrefix, string depth, out List<string> subDirs)
    {
        subDirs = new List<string>();
        List<ArkCloudObject> files = new List<ArkCloudObject>();
        string url = BuildWebDavUrl(baseUrl, relativePrefix);
        if (!url.EndsWith("/")) url += "/";
        byte[] body = Encoding.UTF8.GetBytes("<?xml version=\"1.0\" encoding=\"utf-8\"?><d:propfind xmlns:d=\"DAV:\"><d:prop><d:resourcetype/><d:getcontentlength/><d:getlastmodified/></d:prop></d:propfind>");
        HttpWebRequest req = CreateWebDavRequest("PROPFIND", url, user, secret, 60000);
        req.Headers.Add("Depth", depth);
        req.ContentType = "application/xml; charset=utf-8";
        req.ContentLength = body.Length;

        string xmlText;
        try
        {
            using (Stream rs = req.GetRequestStream())
            {
                rs.Write(body, 0, body.Length);
            }
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
            using (Stream s = resp.GetResponseStream())
            using (StreamReader sr = new StreamReader(s, Encoding.UTF8))
            {
                xmlText = sr.ReadToEnd();
            }
        }
        catch (WebException ex)
        {
            int code = GetHttpStatus(ex);
            if (code == 404) return files;
            throw new IOException("WebDAV PROPFIND failed (" + code + "): " + ReadErrorBody(ex), ex);
        }

        string normPrefix = (relativePrefix ?? string.Empty).Trim('/');
        XmlDocument doc = new XmlDocument();
        doc.LoadXml(xmlText);

        XmlNodeList responses = doc.GetElementsByTagName("*");
        foreach (XmlNode node in responses)
        {
            if (!string.Equals(node.LocalName, "response", StringComparison.OrdinalIgnoreCase)) continue;
            string href = null;
            bool isCollection = false;
            long size = 0;
            string lastMod = null;

            foreach (XmlNode child in node.ChildNodes)
            {
                if (string.Equals(child.LocalName, "href", StringComparison.OrdinalIgnoreCase))
                {
                    href = child.InnerText;
                }
                else if (string.Equals(child.LocalName, "propstat", StringComparison.OrdinalIgnoreCase))
                {
                    bool okStatus = true;
                    XmlNode propNode = null;
                    foreach (XmlNode psChild in child.ChildNodes)
                    {
                        if (string.Equals(psChild.LocalName, "status", StringComparison.OrdinalIgnoreCase))
                        {
                            okStatus = psChild.InnerText.IndexOf(" 200 ", StringComparison.OrdinalIgnoreCase) >= 0;
                        }
                        else if (string.Equals(psChild.LocalName, "prop", StringComparison.OrdinalIgnoreCase))
                        {
                            propNode = psChild;
                        }
                    }
                    if (okStatus && propNode != null)
                    {
                        foreach (XmlNode p in propNode.ChildNodes)
                        {
                            if (string.Equals(p.LocalName, "resourcetype", StringComparison.OrdinalIgnoreCase))
                            {
                                foreach (XmlNode rt in p.ChildNodes)
                                {
                                    if (string.Equals(rt.LocalName, "collection", StringComparison.OrdinalIgnoreCase))
                                    {
                                        isCollection = true;
                                    }
                                }
                            }
                            else if (string.Equals(p.LocalName, "getcontentlength", StringComparison.OrdinalIgnoreCase))
                            {
                                long.TryParse(p.InnerText, NumberStyles.Integer, CultureInfo.InvariantCulture, out size);
                            }
                            else if (string.Equals(p.LocalName, "getlastmodified", StringComparison.OrdinalIgnoreCase))
                            {
                                lastMod = p.InnerText;
                            }
                        }
                    }
                }
            }

            if (string.IsNullOrEmpty(href)) continue;
            string relKey = ExtractRelativeFromHref(baseUrl, href);
            string trimmedRel = relKey.Trim('/');
            if (isCollection)
            {
                if (!string.IsNullOrEmpty(trimmedRel) && !string.Equals(trimmedRel, normPrefix, StringComparison.OrdinalIgnoreCase))
                {
                    subDirs.Add(trimmedRel);
                }
            }
            else if (!string.IsNullOrEmpty(trimmedRel))
            {
                ArkCloudObject obj = new ArkCloudObject();
                obj.Key = trimmedRel;
                obj.Size = size;
                obj.LastModified = lastMod;
                files.Add(obj);
            }
        }
        return files;
    }

    public static long[] WebDavGetQuota(string baseUrl, string user, string secret, string relativePath)
    {
        long[] res = new long[] { -1, -1 };
        try
        {
            string url = BuildWebDavUrl(baseUrl, relativePath);
            if (!url.EndsWith("/")) url += "/";
            byte[] body = Encoding.UTF8.GetBytes("<?xml version=\"1.0\" encoding=\"utf-8\"?><d:propfind xmlns:d=\"DAV:\"><d:prop><d:quota-available-bytes/><d:quota-used-bytes/></d:prop></d:propfind>");
            HttpWebRequest req = CreateWebDavRequest("PROPFIND", url, user, secret, 20000);
            req.Headers.Add("Depth", "0");
            req.ContentType = "application/xml; charset=utf-8";
            req.ContentLength = body.Length;
            using (Stream rs = req.GetRequestStream())
            {
                rs.Write(body, 0, body.Length);
            }
            string xmlText;
            using (HttpWebResponse resp = (HttpWebResponse)req.GetResponse())
            using (Stream s = resp.GetResponseStream())
            using (StreamReader sr = new StreamReader(s, Encoding.UTF8))
            {
                xmlText = sr.ReadToEnd();
            }
            XmlDocument doc = new XmlDocument();
            doc.LoadXml(xmlText);
            XmlNodeList allNodes = doc.GetElementsByTagName("*");
            foreach (XmlNode node in allNodes)
            {
                if (!string.Equals(node.LocalName, "propstat", StringComparison.OrdinalIgnoreCase)) continue;
                bool okStatus = true;
                XmlNode propNode = null;
                foreach (XmlNode psChild in node.ChildNodes)
                {
                    if (string.Equals(psChild.LocalName, "status", StringComparison.OrdinalIgnoreCase))
                    {
                        okStatus = psChild.InnerText.IndexOf(" 200 ", StringComparison.OrdinalIgnoreCase) >= 0;
                    }
                    else if (string.Equals(psChild.LocalName, "prop", StringComparison.OrdinalIgnoreCase))
                    {
                        propNode = psChild;
                    }
                }
                if (okStatus && propNode != null)
                {
                    foreach (XmlNode p in propNode.ChildNodes)
                    {
                        long v;
                        if (string.Equals(p.LocalName, "quota-available-bytes", StringComparison.OrdinalIgnoreCase))
                        {
                            if (long.TryParse(p.InnerText.Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out v) && v >= 0) res[0] = v;
                        }
                        else if (string.Equals(p.LocalName, "quota-used-bytes", StringComparison.OrdinalIgnoreCase))
                        {
                            if (long.TryParse(p.InnerText.Trim(), NumberStyles.Integer, CultureInfo.InvariantCulture, out v) && v >= 0) res[1] = v;
                        }
                    }
                }
            }
        }
        catch { }
        return res;
    }

    public static List<ArkCloudObject> WebDavList(string baseUrl, string user, string secret, string relativePrefix)
    {
        List<string> subDirs;
        try
        {
            return WebDavPropfind(baseUrl, user, secret, relativePrefix, "infinity", out subDirs);
        }
        catch (IOException)
        {
            // Fallback to recursive Depth: 1 when server disables Depth: infinity
            List<ArkCloudObject> allFiles = new List<ArkCloudObject>();
            Queue<string> queue = new Queue<string>();
            HashSet<string> visited = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
            string start = (relativePrefix ?? string.Empty).Trim('/');
            queue.Enqueue(start);
            visited.Add(start);
            int guard = 0;
            while (queue.Count > 0 && guard < 200)
            {
                guard++;
                string current = queue.Dequeue();
                List<string> children;
                List<ArkCloudObject> pageFiles = WebDavPropfind(baseUrl, user, secret, current, "1", out children);
                for (int i = 0; i < pageFiles.Count; i++)
                {
                    allFiles.Add(pageFiles[i]);
                }
                for (int i = 0; i < children.Count; i++)
                {
                    if (!visited.Contains(children[i]))
                    {
                        visited.Add(children[i]);
                        queue.Enqueue(children[i]);
                    }
                }
            }
            return allFiles;
        }
    }
}
'@

if (-not ("ArkCloudClient" -as [type])) {
    Add-Type -TypeDefinition $ArkCloudClientSource -Language CSharp -ReferencedAssemblies @("System.Xml")
}

$script:ArkCloudUtf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Get-CloudStorageProviders {
    return @(
        @{ id = "r2"; label = 'Cloudflare R2 (Recommended - 10 GB free, $0 egress)'; protocol = "s3"; region = "auto"; endpointHint = "<ACCOUNT_ID>.r2.cloudflarestorage.com"; defaultQuotaGB = 10 },
        @{ id = "b2"; label = "Backblaze B2 (10 GB free, S3-compatible)"; protocol = "s3"; region = "us-west-004"; endpointHint = "s3.us-west-004.backblazeb2.com"; defaultQuotaGB = 10 },
        @{ id = "aws"; label = "AWS S3"; protocol = "s3"; region = "ap-southeast-1"; endpointHint = "s3.ap-southeast-1.amazonaws.com"; defaultQuotaGB = 0 },
        @{ id = "wasabi"; label = "Wasabi Hot Cloud Storage"; protocol = "s3"; region = "ap-southeast-1"; endpointHint = "s3.ap-southeast-1.wasabisys.com"; defaultQuotaGB = 0 },
        @{ id = "do"; label = "DigitalOcean Spaces"; protocol = "s3"; region = "sgp1"; endpointHint = "sgp1.digitaloceanspaces.com"; defaultQuotaGB = 0 },
        @{ id = "minio"; label = "MinIO / Self-Hosted S3"; protocol = "s3"; region = "us-east-1"; endpointHint = "https://minio.example.com:9000"; defaultQuotaGB = 0 },
        @{ id = "s3"; label = "Custom S3-Compatible"; protocol = "s3"; region = "us-east-1"; endpointHint = "s3.example.com"; defaultQuotaGB = 0 },
        @{ id = "nextcloud"; label = "Nextcloud / ownCloud (WebDAV)"; protocol = "webdav"; region = ""; endpointHint = "https://cloud.example.com/remote.php/dav/files/USER"; defaultQuotaGB = 0 },
        @{ id = "nas"; label = "Synology / QNAP NAS (WebDAV)"; protocol = "webdav"; region = ""; endpointHint = "https://nas.example.com:5006"; defaultQuotaGB = 0 },
        @{ id = "hetzner"; label = "Hetzner Storage Box (WebDAV)"; protocol = "webdav"; region = ""; endpointHint = "https://uXXXXX.your-storagebox.de"; defaultQuotaGB = 0 },
        @{ id = "webdav"; label = "Koofr / pCloud / Generic WebDAV"; protocol = "webdav"; region = ""; endpointHint = "https://webdav.example.com/path"; defaultQuotaGB = 0 }
    )
}

function Get-CloudStorageConfigPath {
    param([string]$RootDir)
    return (Join-Path $RootDir "manager\cloud-storage.json")
}

function Get-DefaultCloudStorageConfig {
    return @{
        enabled    = $false
        verified   = $false
        provider   = "r2"
        protocol   = "s3"
        endpoint   = ""
        bucket     = ""
        region     = "auto"
        accessKey  = ""
        secretKey  = ""
        basePrefix = "arkmanager"
        quotaGB    = [double]0
    }
}

function Read-CloudStorageConfig {
    param([string]$RootDir)
    $defaults = Get-DefaultCloudStorageConfig
    $path = Get-CloudStorageConfigPath -RootDir $RootDir
    if (-not (Test-Path $path)) { return $defaults }
    $hasVerified = $false
    try {
        $raw = ([System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
        if ([string]::IsNullOrWhiteSpace($raw)) { return $defaults }
        $obj = $raw | ConvertFrom-Json
        if ($null -ne $obj.enabled) { $defaults.enabled = [bool]$obj.enabled }
        if ($null -ne $obj.PSObject.Properties["verified"]) {
            $defaults.verified = [bool]$obj.verified
            $hasVerified = $true
        }
        if ($null -ne $obj.provider) { $defaults.provider = ([string]$obj.provider).Trim().ToLowerInvariant() }
        if ($null -ne $obj.protocol) {
            $proto = ([string]$obj.protocol).Trim().ToLowerInvariant()
            if ($proto -eq "s3" -or $proto -eq "webdav") { $defaults.protocol = $proto }
        }
        if ($null -ne $obj.endpoint) { $defaults.endpoint = ([string]$obj.endpoint).Trim() }
        if ($null -ne $obj.bucket) { $defaults.bucket = ([string]$obj.bucket).Trim().Trim('/') }
        if ($null -ne $obj.region) { $defaults.region = ([string]$obj.region).Trim() }
        if ($null -ne $obj.accessKey) { $defaults.accessKey = ([string]$obj.accessKey).Trim() }
        if ($null -ne $obj.secretKey) { $defaults.secretKey = ([string]$obj.secretKey).Trim() }
        if ($null -ne $obj.basePrefix) { $defaults.basePrefix = ([string]$obj.basePrefix).Trim().Trim('/') }
        if ($null -ne $obj.PSObject.Properties["quotaGB"]) {
            try {
                $qgb = [double]$obj.quotaGB
                if ($qgb -ge 0 -and $qgb -le 100000) { $defaults.quotaGB = [math]::Round($qgb, 2) }
            } catch { }
        }
    } catch { }
    if (-not $hasVerified -and $defaults.enabled -and $defaults.endpoint -and $defaults.accessKey -and $defaults.secretKey) {
        $defaults.verified = $true
    }
    if ([string]::IsNullOrWhiteSpace($defaults.basePrefix)) { $defaults.basePrefix = "arkmanager" }
    if ($defaults.protocol -eq "s3" -and [string]::IsNullOrWhiteSpace($defaults.region)) { $defaults.region = "auto" }
    return $defaults
}

function Write-CloudStorageConfig {
    param([string]$RootDir, [hashtable]$Config)
    $path = Get-CloudStorageConfigPath -RootDir $RootDir
    $parent = Split-Path -Parent $path
    if ($parent -and -not (Test-Path $parent)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
    $clean = Get-DefaultCloudStorageConfig
    foreach ($k in @($clean.Keys)) {
        if ($Config.ContainsKey($k) -and $null -ne $Config[$k]) {
            $clean[$k] = $Config[$k]
        }
    }
    $clean.basePrefix = ([string]$clean.basePrefix).Trim().Trim('/')
    if ([string]::IsNullOrWhiteSpace($clean.basePrefix)) { $clean.basePrefix = "arkmanager" }
    $json = ($clean | ConvertTo-Json -Depth 4) + "`r`n"
    [System.IO.File]::WriteAllText($path, $json, $script:ArkCloudUtf8NoBom)
    return $clean
}

function Parse-QueryStringMap {
    param([string]$Query)
    $map = @{}
    if ([string]::IsNullOrWhiteSpace($Query)) { return $map }
    $q = $Query.TrimStart('?')
    foreach ($pair in ($q -split '&')) {
        if ([string]::IsNullOrWhiteSpace($pair)) { continue }
        $idx = $pair.IndexOf('=')
        if ($idx -lt 0) {
            $k = [System.Uri]::UnescapeDataString($pair.Replace('+', ' '))
            $map[$k.ToLowerInvariant()] = ""
        } else {
            $k = [System.Uri]::UnescapeDataString($pair.Substring(0, $idx).Replace('+', ' '))
            $v = [System.Uri]::UnescapeDataString($pair.Substring($idx + 1).Replace('+', ' '))
            $map[$k.ToLowerInvariant()] = $v
        }
    }
    return $map
}

function Parse-CloudConnectionLink {
    param([string]$Link)
    $raw = ([string]$Link).Trim()
    if ([string]::IsNullOrWhiteSpace($raw)) {
        throw "Connection link cannot be empty."
    }

    $m = [regex]::Match($raw, '^([a-zA-Z][a-zA-Z0-9+\-.]*)://(.*)$')
    if (-not $m.Success) {
        throw "Invalid connection link. Expected s3://ACCESS:SECRET@ENDPOINT/BUCKET?region=... or webdav://USER:PASS@HOST/PATH"
    }

    $scheme = $m.Groups[1].Value.ToLowerInvariant()
    $rest = $m.Groups[2].Value
    $queryStr = ""
    $qIdx = $rest.IndexOf('?')
    if ($qIdx -ge 0) {
        $queryStr = $rest.Substring($qIdx + 1)
        $rest = $rest.Substring(0, $qIdx)
    }
    $qmap = Parse-QueryStringMap -Query $queryStr

    # Split credentials from host/path using the LAST '@' so secrets containing '@' work cleanly if unencoded too
    $atIdx = $rest.LastIndexOf('@')
    if ($atIdx -lt 0) {
        throw "Connection link is missing credentials (expected user:secret@host)."
    }
    $credPart = $rest.Substring(0, $atIdx)
    $hostPathPart = $rest.Substring($atIdx + 1)

    $colonIdx = $credPart.IndexOf(':')
    if ($colonIdx -lt 0) {
        throw "Connection link credentials must include both access key/user and secret (separated by ':')."
    }
    $userRaw = $credPart.Substring(0, $colonIdx)
    $passRaw = $credPart.Substring($colonIdx + 1)
    $user = [System.Uri]::UnescapeDataString($userRaw)
    $pass = [System.Uri]::UnescapeDataString($passRaw)

    $slashIdx = $hostPathPart.IndexOf('/')
    $hostPart = if ($slashIdx -ge 0) { $hostPathPart.Substring(0, $slashIdx) } else { $hostPathPart }
    $pathPart = if ($slashIdx -ge 0) { $hostPathPart.Substring($slashIdx + 1).Trim('/') } else { "" }
    if ([string]::IsNullOrWhiteSpace($hostPart)) {
        throw "Connection link is missing host/endpoint."
    }

    $prefix = if ($qmap.ContainsKey("prefix") -and -not [string]::IsNullOrWhiteSpace($qmap["prefix"])) {
        $qmap["prefix"].Trim().Trim('/')
    } else {
        "arkmanager"
    }

    if ($scheme -eq "s3" -or $scheme -eq "s3+http") {
        $bucket = ""
        $endpointPath = ""
        if (-not [string]::IsNullOrWhiteSpace($pathPart)) {
            $segs = @($pathPart -split '/')
            $bucket = $segs[0]
            if ($segs.Length -gt 1) {
                $endpointPath = "/" + (($segs[1..($segs.Length - 1)]) -join '/')
            }
        }
        if ([string]::IsNullOrWhiteSpace($bucket)) {
            throw "S3 connection link must include a bucket name: s3://KEY:SECRET@ENDPOINT/BUCKET"
        }
        $useHttp = ($scheme -eq "s3+http") -or ($qmap.ContainsKey("tls") -and $qmap["tls"] -eq "0") -or ($qmap.ContainsKey("insecure") -and $qmap["insecure"] -eq "1")
        $endpointScheme = if ($useHttp) { "http://" } else { "" }
        $region = if ($qmap.ContainsKey("region") -and -not [string]::IsNullOrWhiteSpace($qmap["region"])) { $qmap["region"].Trim() } else { "auto" }
        $provider = if ($qmap.ContainsKey("provider") -and -not [string]::IsNullOrWhiteSpace($qmap["provider"])) {
            $qmap["provider"].Trim().ToLowerInvariant()
        } elseif ($hostPart -match 'r2\.cloudflarestorage\.com') {
            "r2"
        } elseif ($hostPart -match 'backblazeb2\.com') {
            "b2"
        } elseif ($hostPart -match 'amazonaws\.com') {
            "aws"
        } elseif ($hostPart -match 'wasabisys\.com') {
            "wasabi"
        } elseif ($hostPart -match 'digitaloceanspaces\.com') {
            "do"
        } else {
            "s3"
        }
        return @{
            protocol   = "s3"
            provider   = $provider
            endpoint   = ($endpointScheme + $hostPart + $endpointPath)
            bucket     = $bucket
            region     = $region
            accessKey  = $user
            secretKey  = $pass
            basePrefix = $prefix
        }
    }

    if ($scheme -eq "webdav" -or $scheme -eq "webdavs" -or $scheme -eq "https" -or $scheme -eq "http") {
        $httpScheme = if ($scheme -eq "http") { "http://" } else { "https://" }
        $fullEndpoint = $httpScheme + $hostPart + $(if ($pathPart) { "/" + $pathPart } else { "" })
        $provider = if ($qmap.ContainsKey("provider") -and -not [string]::IsNullOrWhiteSpace($qmap["provider"])) {
            $qmap["provider"].Trim().ToLowerInvariant()
        } elseif ($hostPart -match 'your-storagebox\.de') {
            "hetzner"
        } elseif ($pathPart -match 'remote\.php/dav') {
            "nextcloud"
        } else {
            "webdav"
        }
        return @{
            protocol   = "webdav"
            provider   = $provider
            endpoint   = $fullEndpoint
            bucket     = ""
            region     = ""
            accessKey  = $user
            secretKey  = $pass
            basePrefix = $prefix
        }
    }

    throw "Unsupported connection link scheme '$scheme'. Use s3://, s3+http://, webdav://, webdavs://, or https://."
}

function Build-CloudConnectionLink {
    param([hashtable]$Config)
    if (-not $Config) { return "" }
    $proto = ([string]$Config.protocol).ToLowerInvariant()
    $ep = ([string]$Config.endpoint).Trim()
    $ak = ([string]$Config.accessKey).Trim()
    $sk = ([string]$Config.secretKey).Trim()
    if ([string]::IsNullOrWhiteSpace($ep) -or [string]::IsNullOrWhiteSpace($ak) -or [string]::IsNullOrWhiteSpace($sk)) {
        return ""
    }
    $encUser = [ArkCloudClient]::AwsUriEncode($ak, $true)
    $encPass = [ArkCloudClient]::AwsUriEncode($sk, $true)
    $prefix = ([string]$Config.basePrefix).Trim().Trim('/')
    if ([string]::IsNullOrWhiteSpace($prefix)) { $prefix = "arkmanager" }

    if ($proto -eq "webdav") {
        $scheme = "webdav"
        $stripped = $ep
        if ($ep -match '^http://(.+)$') { $scheme = "http"; $stripped = $Matches[1] }
        elseif ($ep -match '^https://(.+)$') { $scheme = "webdavs"; $stripped = $Matches[1] }
        $stripped = $stripped.TrimEnd('/')
        $q = [System.Collections.Generic.List[string]]::new()
        if ($prefix -ne "arkmanager") { $q.Add("prefix=" + [ArkCloudClient]::AwsUriEncode($prefix, $true)) }
        if ($Config.provider -and $Config.provider -ne "webdav") { $q.Add("provider=" + [ArkCloudClient]::AwsUriEncode([string]$Config.provider, $true)) }
        $qs = if ($q.Count -gt 0) { "?" + ($q -join "&") } else { "" }
        return "${scheme}://${encUser}:${encPass}@${stripped}${qs}"
    }

    # S3
    $bucket = ([string]$Config.bucket).Trim().Trim('/')
    if ([string]::IsNullOrWhiteSpace($bucket)) { return "" }
    $isHttp = $false
    $hostPart = $ep
    if ($ep -match '^http://(.+)$') { $isHttp = $true; $hostPart = $Matches[1] }
    elseif ($ep -match '^https://(.+)$') { $hostPart = $Matches[1] }
    $hostPart = $hostPart.TrimEnd('/')
    $s3Scheme = if ($isHttp) { "s3+http" } else { "s3" }
    $region = if ([string]::IsNullOrWhiteSpace($Config.region)) { "auto" } else { ([string]$Config.region).Trim() }
    $q = [System.Collections.Generic.List[string]]::new()
    $q.Add("region=" + [ArkCloudClient]::AwsUriEncode($region, $true))
    if ($Config.provider) { $q.Add("provider=" + [ArkCloudClient]::AwsUriEncode([string]$Config.provider, $true)) }
    if ($prefix -ne "arkmanager") { $q.Add("prefix=" + [ArkCloudClient]::AwsUriEncode($prefix, $true)) }
    return "${s3Scheme}://${encUser}:${encPass}@${hostPart}/${bucket}?" + ($q -join "&")
}

function Sanitize-CloudSlug {
    param([string]$Value, [string]$Fallback = "default")
    $s = ([string]$Value).Trim().ToLowerInvariant()
    $s = ($s -replace '[^a-z0-9-]+', '-').Trim('-')
    if ($s.Length -gt 48) { $s = $s.Substring(0, 48).TrimEnd('-') }
    if ([string]::IsNullOrWhiteSpace($s)) { return $Fallback }
    return $s
}

function Assert-CloudConfigReady {
    param([hashtable]$Config)
    if (-not $Config) { throw "Cloud storage config is missing." }
    if ([string]::IsNullOrWhiteSpace($Config.endpoint)) { throw "Cloud storage Endpoint URL is required." }
    if ([string]::IsNullOrWhiteSpace($Config.accessKey)) { throw "Cloud storage Access Key / Username is required." }
    if ([string]::IsNullOrWhiteSpace($Config.secretKey)) { throw "Cloud storage Secret Key / Password is required." }
    if ($Config.protocol -eq "s3" -and [string]::IsNullOrWhiteSpace($Config.bucket)) {
        throw "S3 Bucket name is required."
    }
}

function Get-CloudKey {
    param([hashtable]$Config, [string]$SubPath)
    $base = ([string]$Config.basePrefix).Trim().Trim('/')
    if ([string]::IsNullOrWhiteSpace($base)) { $base = "arkmanager" }
    $sub = ([string]$SubPath).TrimStart('/')
    if ([string]::IsNullOrWhiteSpace($sub)) { return $base }
    return "$base/$sub"
}

function Invoke-CloudListRaw {
    param([hashtable]$Config, [string]$SubPrefix)
    Assert-CloudConfigReady -Config $Config
    $fullPrefix = Get-CloudKey -Config $Config -SubPath $SubPrefix
    if ($Config.protocol -eq "webdav") {
        return @([ArkCloudClient]::WebDavList($Config.endpoint, $Config.accessKey, $Config.secretKey, $fullPrefix))
    }
    $reg = if ([string]::IsNullOrWhiteSpace($Config.region)) { "auto" } else { $Config.region }
    return @([ArkCloudClient]::ListObjects($Config.endpoint, $Config.bucket, $reg, $Config.accessKey, $Config.secretKey, $fullPrefix, $false))
}

function Invoke-CloudUploadFileRaw {
    param([hashtable]$Config, [string]$SubKey, [string]$LocalPath, [string]$ContentType = "application/zip")
    Assert-CloudConfigReady -Config $Config
    $key = Get-CloudKey -Config $Config -SubPath $SubKey
    if ($Config.protocol -eq "webdav") {
        [ArkCloudClient]::WebDavUploadFile($Config.endpoint, $Config.accessKey, $Config.secretKey, $key, $LocalPath, $ContentType)
    } else {
        $reg = if ([string]::IsNullOrWhiteSpace($Config.region)) { "auto" } else { $Config.region }
        [ArkCloudClient]::UploadFile($Config.endpoint, $Config.bucket, $reg, $Config.accessKey, $Config.secretKey, $key, $LocalPath, $ContentType, $false)
    }
    return $key
}

function Invoke-CloudUploadStringRaw {
    param([hashtable]$Config, [string]$SubKey, [string]$Content, [string]$ContentType = "application/json; charset=utf-8")
    Assert-CloudConfigReady -Config $Config
    $key = Get-CloudKey -Config $Config -SubPath $SubKey
    if ($Config.protocol -eq "webdav") {
        [ArkCloudClient]::WebDavUploadString($Config.endpoint, $Config.accessKey, $Config.secretKey, $key, $Content, $ContentType)
    } else {
        $reg = if ([string]::IsNullOrWhiteSpace($Config.region)) { "auto" } else { $Config.region }
        [ArkCloudClient]::UploadString($Config.endpoint, $Config.bucket, $reg, $Config.accessKey, $Config.secretKey, $key, $Content, $ContentType, $false)
    }
    return $key
}

function Invoke-CloudDownloadFileRaw {
    param([hashtable]$Config, [string]$SubKey, [string]$LocalPath)
    Assert-CloudConfigReady -Config $Config
    $key = Get-CloudKey -Config $Config -SubPath $SubKey
    if ($Config.protocol -eq "webdav") {
        return [ArkCloudClient]::WebDavDownloadFile($Config.endpoint, $Config.accessKey, $Config.secretKey, $key, $LocalPath)
    }
    $reg = if ([string]::IsNullOrWhiteSpace($Config.region)) { "auto" } else { $Config.region }
    return [ArkCloudClient]::DownloadFile($Config.endpoint, $Config.bucket, $reg, $Config.accessKey, $Config.secretKey, $key, $LocalPath, $false)
}

function Invoke-CloudDownloadStringRaw {
    param([hashtable]$Config, [string]$SubKey)
    Assert-CloudConfigReady -Config $Config
    $key = Get-CloudKey -Config $Config -SubPath $SubKey
    if ($Config.protocol -eq "webdav") {
        return [ArkCloudClient]::WebDavDownloadString($Config.endpoint, $Config.accessKey, $Config.secretKey, $key)
    }
    $reg = if ([string]::IsNullOrWhiteSpace($Config.region)) { "auto" } else { $Config.region }
    return [ArkCloudClient]::DownloadString($Config.endpoint, $Config.bucket, $reg, $Config.accessKey, $Config.secretKey, $key, $false)
}

function Invoke-CloudDeleteRaw {
    param([hashtable]$Config, [string]$SubKey)
    Assert-CloudConfigReady -Config $Config
    $key = Get-CloudKey -Config $Config -SubPath $SubKey
    if ($Config.protocol -eq "webdav") {
        [ArkCloudClient]::WebDavDelete($Config.endpoint, $Config.accessKey, $Config.secretKey, $key)
    } else {
        $reg = if ([string]::IsNullOrWhiteSpace($Config.region)) { "auto" } else { $Config.region }
        [ArkCloudClient]::DeleteObject($Config.endpoint, $Config.bucket, $reg, $Config.accessKey, $Config.secretKey, $key, $false)
    }
}

function Get-CloudStorageUsageInfo {
    param([hashtable]$Config, [string]$ProfileId = "")
    Assert-CloudConfigReady -Config $Config
    $items = @(Invoke-CloudListRaw -Config $Config -SubPrefix "")
    [int64]$usedBytes = 0
    [int64]$profileUsedBytes = 0
    $profileBackupCount = 0
    $pidClean = Sanitize-CloudSlug -Value $ProfileId -Fallback ""
    $profBackupPrefix = if ($pidClean) {
        (Get-CloudKey -Config $Config -SubPath "profiles/$pidClean/backups").TrimEnd('/') + "/"
    } else { "" }

    foreach ($it in $items) {
        $sz = [int64]0
        try { $sz = [int64]$it.Size } catch { $sz = 0 }
        $usedBytes += $sz
        if ($profBackupPrefix) {
            $k = ([string]$it.Key).TrimStart('/')
            if ($k.StartsWith($profBackupPrefix, [System.StringComparison]::OrdinalIgnoreCase) -and $k -match '\.zip$') {
                $profileUsedBytes += $sz
                $profileBackupCount++
            }
        }
    }

    [int64]$detectedAvail = -1
    [int64]$detectedTotal = 0
    if ($Config.protocol -eq "webdav") {
        $q = [ArkCloudClient]::WebDavGetQuota($Config.endpoint, $Config.accessKey, $Config.secretKey, $Config.basePrefix)
        if ($q -and $q.Length -ge 2) {
            $detectedAvail = [int64]$q[0]
            $detectedUsed = [int64]$q[1]
            if ($detectedAvail -ge 0) {
                $detectedTotal = $detectedAvail + $(if ($detectedUsed -ge 0) { $detectedUsed } else { $usedBytes })
            }
        }
    }

    $manualQuotaGB = if ($Config.ContainsKey("quotaGB") -and $null -ne $Config.quotaGB) { [double]$Config.quotaGB } else { 0 }
    [int64]$totalBytes = 0
    $quotaSource = "unknown"
    if ($manualQuotaGB -gt 0) {
        $totalBytes = [int64][math]::Round($manualQuotaGB * 1GB)
        $quotaSource = "manual"
    }
    elseif ($detectedTotal -gt 0) {
        $totalBytes = $detectedTotal
        $quotaSource = "webdav-auto"
    }
    else {
        $prov = @(Get-CloudStorageProviders | Where-Object { $_.id -eq ([string]$Config.provider).ToLowerInvariant() } | Select-Object -First 1)
        if ($prov -and $prov.defaultQuotaGB -gt 0) {
            $totalBytes = [int64][math]::Round(([double]$prov.defaultQuotaGB) * 1GB)
            $quotaSource = "provider-default"
        }
    }

    [int64]$usableBytes = 0
    if ($quotaSource -eq "webdav-auto" -and $detectedAvail -ge 0) {
        $usableBytes = $detectedAvail + $profileUsedBytes
    }
    elseif ($totalBytes -gt 0) {
        $otherBytes = [double]($usedBytes - $profileUsedBytes)
        if ($otherBytes -lt 0) { $otherBytes = 0 }
        $usableBytes = [int64][math]::Max(0.0, [double]$totalBytes - $otherBytes)
    }

    return @{
        totalBytes         = $totalBytes
        usedBytes          = $usedBytes
        profileUsedBytes   = $profileUsedBytes
        usableBytes        = $usableBytes
        quotaGB            = $manualQuotaGB
        quotaSource        = $quotaSource
        detectedTotalBytes = $detectedTotal
        objectCount        = $items.Count
        profileBackupCount = $profileBackupCount
    }
}

function Test-CloudStorageConnection {
    param([hashtable]$Config)
    Assert-CloudConfigReady -Config $Config
    $items = @(Invoke-CloudListRaw -Config $Config -SubPrefix "")
    return @{
        ok          = $true
        message     = "Connected successfully! Found $($items.Count) object(s) under prefix '$($Config.basePrefix)'."
        objectCount = $items.Count
    }
}

function Get-CloudProfiles {
    param([hashtable]$Config)
    Assert-CloudConfigReady -Config $Config
    $prefixBase = (Get-CloudKey -Config $Config -SubPath "profiles").TrimEnd('/') + "/"
    $items = @(Invoke-CloudListRaw -Config $Config -SubPrefix "profiles/")
    $ids = [System.Collections.Generic.List[string]]::new()
    $backupCounts = @{}
    $latestByProf = @{}

    foreach ($it in $items) {
        $k = ([string]$it.Key).TrimStart('/')
        if (-not $k.StartsWith($prefixBase, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
        $rem = $k.Substring($prefixBase.Length)
        $segs = $rem -split '/'
        if ($segs.Length -lt 2) { continue }
        $profId = $segs[0].ToLowerInvariant()
        if (-not $ids.Contains($profId)) { $ids.Add($profId) }
        if ($segs.Length -ge 3 -and $segs[1] -eq "backups" -and $segs[2] -match '\.zip$') {
            if (-not $backupCounts.ContainsKey($profId)) { $backupCounts[$profId] = 0 }
            $backupCounts[$profId]++
            $fn = $segs[2]
            if (-not $latestByProf.ContainsKey($profId) -or $fn -gt $latestByProf[$profId]) {
                $latestByProf[$profId] = $fn
            }
        }
    }

    $profiles = [System.Collections.Generic.List[object]]::new()
    foreach ($profId in $ids) {
        $meta = $null
        $raw = Invoke-CloudDownloadStringRaw -Config $Config -SubKey "profiles/$profId/profile.json"
        if ($raw) {
            try { $meta = $raw | ConvertFrom-Json } catch { }
        }
        $profiles.Add(@{
            profileId      = $profId
            displayName    = if ($meta -and $meta.displayName) { [string]$meta.displayName } else { $profId }
            sessionName    = if ($meta -and $meta.sessionName) { [string]$meta.sessionName } else { $profId }
            mapName        = if ($meta -and $meta.mapName) { [string]$meta.mapName } else { "Unknown" }
            mapModId       = if ($meta -and $meta.mapModId) { [string]$meta.mapModId } else { "" }
            modIds         = if ($meta -and $meta.modIds) { @($meta.modIds) } else { @() }
            gamePort       = if ($meta -and $meta.gamePort) { [string]$meta.gamePort } else { "" }
            queryPort      = if ($meta -and $meta.queryPort) { [string]$meta.queryPort } else { "" }
            rconPort       = if ($meta -and $meta.rconPort) { [string]$meta.rconPort } else { "" }
            clusterEnabled = if ($meta -and $null -ne $meta.clusterEnabled) { [bool]$meta.clusterEnabled } else { $false }
            clusterId      = if ($meta -and $meta.clusterId) { [string]$meta.clusterId } else { "" }
            hasBundle      = if ($meta -and $null -ne $meta.hasBundle) { [bool]$meta.hasBundle } else { $false }
            backupCount    = if ($backupCounts.ContainsKey($profId)) { [int]$backupCounts[$profId] } else { 0 }
            latestBackup   = if ($latestByProf.ContainsKey($profId)) { $latestByProf[$profId] } elseif ($meta -and $meta.latestBackup) { [string]$meta.latestBackup } else { $null }
            updatedAt      = if ($meta -and $meta.updatedAt) { [string]$meta.updatedAt } else { $null }
        })
    }
    return @($profiles | Sort-Object { $_.profileId })
}

function Get-CloudProfileBackups {
    param([hashtable]$Config, [string]$ProfileId)
    Assert-CloudConfigReady -Config $Config
    $pidClean = Sanitize-CloudSlug -Value $ProfileId -Fallback ""
    if (-not $pidClean) { return @() }
    $items = @(Invoke-CloudListRaw -Config $Config -SubPrefix "profiles/$pidClean/backups/")
    $list = [System.Collections.Generic.List[object]]::new()
    foreach ($it in $items) {
        $k = [string]$it.Key
        $name = [System.IO.Path]::GetFileName($k)
        if ($name -notmatch '\.zip$') { continue }
        $lm = [string]$it.LastModified
        $sortKey = $lm
        try {
            $dt = [DateTimeOffset]::Parse($lm, [System.Globalization.CultureInfo]::InvariantCulture)
            $lm = $dt.ToLocalTime().ToString("yyyy-MM-dd HH:mm:ss")
            $sortKey = $dt.UtcDateTime.ToString("o")
        } catch { }
        $list.Add([PSCustomObject]@{
            name         = $name
            sizeBytes    = [int64]$it.Size
            sizeMB       = [math]::Round(([double]$it.Size) / 1MB, 2)
            lastModified = $lm
            sortKey      = $sortKey
            key          = $k
        })
    }
    return @($list | Sort-Object sortKey -Descending)
}

function Read-SimpleConfigBatMap {
    param([string]$ConfigBatPath)
    $map = @{}
    if (-not (Test-Path $ConfigBatPath)) { return $map }
    $raw = ([System.IO.File]::ReadAllText($ConfigBatPath, [System.Text.Encoding]::UTF8)) -replace "^\uFEFF", ""
    foreach ($line in ($raw -split "\r?\n")) {
        if ($line -match '^\s*set\s+"([^"=]+)=(.*)"\s*$') {
            $map[$Matches[1].Trim()] = $Matches[2]
        }
    }
    return $map
}

function New-ProfileBundleZip {
    param([string]$RootDir, [string]$ProfileId, [string]$DestZipPath)
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $profilesScript = Join-Path $RootDir "scripts\profiles.ps1"
    if (Test-Path $profilesScript) { . $profilesScript }

    $stamp = Get-Date -Format "yyyyMMdd-HHmmssfff"
    $stageDir = Join-Path ([System.IO.Path]::GetTempPath()) ("ark-prof-bundle-" + $stamp)
    try {
        $null = Copy-ProfileBackupStage -RootDir $RootDir -ProfileId $ProfileId -StageDir $stageDir -IncludeManagerConfig $true -IncludeGameConfig $true -IncludeGameSave $false
        if (Test-Path -LiteralPath $DestZipPath) { Remove-Item -LiteralPath $DestZipPath -Force }
        [System.IO.Compression.ZipFile]::CreateFromDirectory($stageDir, $DestZipPath, [System.IO.Compression.CompressionLevel]::Optimal, $false)
    } finally {
        if (Test-Path -LiteralPath $stageDir) { Remove-Item -LiteralPath $stageDir -Recurse -Force -ErrorAction SilentlyContinue }
    }
}

function Sync-CloudProfileBundle {
    param([string]$RootDir, [hashtable]$Config, [string]$ProfileId, [string]$LatestBackupOverride = $null)
    Assert-CloudConfigReady -Config $Config
    $profilesScript = Join-Path $RootDir "scripts\profiles.ps1"
    if (Test-Path $profilesScript) { . $profilesScript }
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $ProfileId
    $pidClean = $p.ProfileId
    $meta = Read-ProfileMeta -RootDir $RootDir -ProfileId $pidClean
    $cfgMap = Read-SimpleConfigBatMap -ConfigBatPath $p.ConfigBat

    $tmpZip = Join-Path ([System.IO.Path]::GetTempPath()) ("ark-prof-upload-" + (Get-Date -Format "yyyyMMddHHmmssfff") + ".zip")
    try {
        New-ProfileBundleZip -RootDir $RootDir -ProfileId $pidClean -DestZipPath $tmpZip
        [void](Invoke-CloudUploadFileRaw -Config $Config -SubKey "profiles/$pidClean/profile-bundle.zip" -LocalPath $tmpZip -ContentType "application/zip")

        $modIds = @()
        if ($cfgMap.ContainsKey("MOD_IDS") -and -not [string]::IsNullOrWhiteSpace($cfgMap["MOD_IDS"])) {
            $modIds = @($cfgMap["MOD_IDS"] -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -match '^\d+$' })
        }

        $latestBackup = $LatestBackupOverride
        if ([string]::IsNullOrWhiteSpace($latestBackup)) {
            $existingRaw = Invoke-CloudDownloadStringRaw -Config $Config -SubKey "profiles/$pidClean/profile.json"
            if ($existingRaw) {
                try {
                    $ex = $existingRaw | ConvertFrom-Json
                    if ($ex.latestBackup) { $latestBackup = [string]$ex.latestBackup }
                } catch { }
            }
        }

        $cloudManifest = @{
            profileId      = $pidClean
            displayName    = $meta.displayName
            sessionName    = if ($cfgMap.ContainsKey("SESSION_NAME") -and $cfgMap["SESSION_NAME"]) { $cfgMap["SESSION_NAME"] } else { $meta.displayName }
            mapName        = if ($cfgMap.ContainsKey("MAP_NAME") -and $cfgMap["MAP_NAME"]) { $cfgMap["MAP_NAME"] } else { "Unknown" }
            mapModId       = if ($cfgMap.ContainsKey("MAP_MOD_ID")) { $cfgMap["MAP_MOD_ID"] } else { "" }
            modIds         = $modIds
            gamePort       = if ($cfgMap.ContainsKey("GAME_PORT")) { $cfgMap["GAME_PORT"] } else { "7777" }
            queryPort      = if ($cfgMap.ContainsKey("QUERY_PORT")) { $cfgMap["QUERY_PORT"] } else { "27015" }
            rconPort       = if ($cfgMap.ContainsKey("RCON_PORT")) { $cfgMap["RCON_PORT"] } else { "27020" }
            clusterEnabled = [bool]$meta.clusterEnabled
            clusterId      = [string]$meta.clusterId
            cloudAutoSync        = [bool]$meta.cloudAutoSync
            cloudRetentionPolicy = if ($meta.cloudRetentionPolicy) { [string]$meta.cloudRetentionPolicy } else { "smart" }
            cloudKeepTodayCount  = if ($null -ne $meta.cloudKeepTodayCount) { [int]$meta.cloudKeepTodayCount } else { 0 }
            cloudKeepPerDay      = if ($null -ne $meta.cloudKeepPerDay -and [int]$meta.cloudKeepPerDay -ge 1) { [int]$meta.cloudKeepPerDay } else { 1 }
            cloudKeepDays        = if ($null -ne $meta.cloudKeepDays -and [int]$meta.cloudKeepDays -ge 1) { [int]$meta.cloudKeepDays } else { 7 }
            cloudKeepPerWeek     = if ($null -ne $meta.cloudKeepPerWeek -and [int]$meta.cloudKeepPerWeek -ge 1) { [int]$meta.cloudKeepPerWeek } else { 1 }
            cloudKeepWeeks       = if ($null -ne $meta.cloudKeepWeeks) { [int]$meta.cloudKeepWeeks } else { 4 }
            cloudKeepCount       = [int]$meta.cloudKeepCount
            cloudAllocEnabled    = [bool]$meta.cloudAllocEnabled
            cloudAllocPercent    = if ($null -ne $meta.cloudAllocPercent -and [int]$meta.cloudAllocPercent -ge 1) { [int]$meta.cloudAllocPercent } else { 80 }
            hasBundle      = $true
            latestBackup   = $latestBackup
            updatedAt      = (Get-Date).ToUniversalTime().ToString("o")
        }
        [void](Invoke-CloudUploadStringRaw -Config $Config -SubKey "profiles/$pidClean/profile.json" -Content ($cloudManifest | ConvertTo-Json -Depth 5))

        return @{
            ok      = $true
            message = "Synced profile '$pidClean' (configs, INIs, mods, launch options & manager settings) to cloud."
            profile = $cloudManifest
        }
    } finally {
        if (Test-Path -LiteralPath $tmpZip) { Remove-Item -LiteralPath $tmpZip -Force -ErrorAction SilentlyContinue }
    }
}

function Get-CloudBackupsIndex {
    param([hashtable]$Config, [string]$ProfileId)
    $map = [hashtable]::new([System.StringComparer]::OrdinalIgnoreCase)
    try {
        Assert-CloudConfigReady -Config $Config
        $pidClean = Sanitize-CloudSlug -Value $ProfileId -Fallback ""
        if (-not $pidClean) { return $map }
        $raw = Invoke-CloudDownloadStringRaw -Config $Config -SubKey "profiles/$pidClean/backups-index.json"
        if ([string]::IsNullOrWhiteSpace($raw)) { return $map }
        $obj = ($raw -replace "^\uFEFF", "") | ConvertFrom-Json
        if ($null -eq $obj) { return $map }
        foreach ($prop in $obj.PSObject.Properties) {
            $k = ([string]$prop.Name).Trim()
            $v = $prop.Value
            if (-not $k -or $null -eq $v -or $null -eq $v.includes) { continue }
            $map[$k] = @{
                includes        = @{
                    managerConfig = [bool]$v.includes.managerConfig
                    gameConfig    = [bool]$v.includes.gameConfig
                    gameSave      = [bool]$v.includes.gameSave
                }
                hasManifest     = [bool]$v.hasManifest
                modProfileCount = if ($null -ne $v.PSObject.Properties["modProfileCount"]) { [int]$v.modProfileCount } else { 0 }
            }
        }
    } catch { }
    return $map
}

function Save-CloudBackupsIndex {
    param([hashtable]$Config, [string]$ProfileId, [hashtable]$Index)
    Assert-CloudConfigReady -Config $Config
    $pidClean = Sanitize-CloudSlug -Value $ProfileId -Fallback ""
    if (-not $pidClean) { return }
    $serial = @{}
    foreach ($k in @($Index.Keys)) {
        $entry = $Index[$k]
        if ($null -eq $entry -or $null -eq $entry.includes) { continue }
        $serial[[string]$k] = @{
            includes        = @{
                managerConfig = [bool]$entry.includes.managerConfig
                gameConfig    = [bool]$entry.includes.gameConfig
                gameSave      = [bool]$entry.includes.gameSave
            }
            hasManifest     = [bool]$entry.hasManifest
            modProfileCount = [int]$entry.modProfileCount
        }
    }
    $json = ConvertTo-Json -InputObject $serial -Depth 5 -Compress
    if ([string]::IsNullOrWhiteSpace($json)) { $json = "{}" }
    [void](Invoke-CloudUploadStringRaw -Config $Config -SubKey "profiles/$pidClean/backups-index.json" -Content $json -ContentType "application/json; charset=utf-8")
}

function Update-CloudBackupsIndexEntry {
    param(
        [hashtable]$Config,
        [string]$ProfileId,
        [string]$ZipName = "",
        [hashtable]$Manifest = $null,
        [string[]]$RemoveNames = @()
    )
    try {
        $pidClean = Sanitize-CloudSlug -Value $ProfileId -Fallback ""
        if (-not $pidClean) { return }
        $idx = Get-CloudBackupsIndex -Config $Config -ProfileId $pidClean
        $changed = $false
        if ($ZipName -and $null -ne $Manifest -and $null -ne $Manifest.includes) {
            $idx[$ZipName] = @{
                includes        = @{
                    managerConfig = [bool]$Manifest.includes.managerConfig
                    gameConfig    = [bool]$Manifest.includes.gameConfig
                    gameSave      = [bool]$Manifest.includes.gameSave
                }
                hasManifest     = [bool]$Manifest.hasManifest
                modProfileCount = [int]$Manifest.modProfileCount
            }
            $changed = $true
        }
        foreach ($rm in @($RemoveNames)) {
            $rmClean = ([string]$rm).Trim()
            if ($rmClean -and $idx.ContainsKey($rmClean)) {
                $idx.Remove($rmClean)
                $changed = $true
            }
        }
        if ($changed) {
            Save-CloudBackupsIndex -Config $Config -ProfileId $pidClean -Index $idx
        }
    } catch { }
}

function Upload-CloudProfileBackupZip {
    param([string]$RootDir, [hashtable]$Config, [string]$ProfileId, [string]$LocalZipPath)
    Assert-CloudConfigReady -Config $Config
    $profilesScript = Join-Path $RootDir "scripts\profiles.ps1"
    if (Test-Path $profilesScript) { . $profilesScript }
    if (-not (Test-Path -LiteralPath $LocalZipPath)) { throw "Local backup file not found: $LocalZipPath" }

    $pidClean = Sanitize-CloudSlug -Value $ProfileId -Fallback ""
    if (-not $pidClean) { throw "Profile ID is required." }
    $meta = Read-ProfileMeta -RootDir $RootDir -ProfileId $pidClean
    $zipName = [System.IO.Path]::GetFileName($LocalZipPath)
    $subKey = "profiles/$pidClean/backups/$zipName"
    [void](Invoke-CloudUploadFileRaw -Config $Config -SubKey $subKey -LocalPath $LocalZipPath -ContentType "application/zip")

    $pruned = 0
    $policy = if ($meta.cloudRetentionPolicy) { [string]$meta.cloudRetentionPolicy } else { "smart" }
    $keepTodayCount = if ($null -ne $meta.cloudKeepTodayCount) { [int]$meta.cloudKeepTodayCount } else { 0 }
    $keepPerDay = if ($null -ne $meta.cloudKeepPerDay -and [int]$meta.cloudKeepPerDay -ge 1) { [int]$meta.cloudKeepPerDay } else { 1 }
    $keepDays = if ($null -ne $meta.cloudKeepDays -and [int]$meta.cloudKeepDays -ge 1) { [int]$meta.cloudKeepDays } else { 7 }
    $keepPerWeek = if ($null -ne $meta.cloudKeepPerWeek -and [int]$meta.cloudKeepPerWeek -ge 1) { [int]$meta.cloudKeepPerWeek } else { 1 }
    $keepWeeks = if ($null -ne $meta.cloudKeepWeeks) { [int]$meta.cloudKeepWeeks } else { 4 }
    $keepCount = [int]$meta.cloudKeepCount
    [int64]$maxCloudBudgetBytes = 0
    $usage = $null
    if ($meta.cloudAllocEnabled -and [int]$meta.cloudAllocPercent -gt 0) {
        try {
            $usage = Get-CloudStorageUsageInfo -Config $Config -ProfileId $pidClean
            if ($usage -and $usage.usableBytes -gt 0) {
                $cpct = [math]::Min(90, [math]::Max(1, [int]$meta.cloudAllocPercent))
                $maxCloudBudgetBytes = [int64][math]::Floor([double]$usage.usableBytes * ($cpct / 100.0))
            }
        } catch { }
    }
    $cloudList = @(Get-CloudProfileBackups -Config $Config -ProfileId $pidClean)
    $toPrune = @(Select-BackupsToPrune -Items $cloudList -Policy $policy -KeepTodayCount $keepTodayCount -KeepPerDay $keepPerDay -DailyDays $keepDays -KeepPerWeek $keepPerWeek -KeepWeeks $keepWeeks -KeepCount $keepCount -MaxBudgetBytes $maxCloudBudgetBytes)
    $prunedNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($old in $toPrune) {
        try {
            Invoke-CloudDeleteRaw -Config $Config -SubKey ("profiles/$pidClean/backups/" + $old.name)
            [void]$prunedNames.Add([string]$old.name)
            $pruned++
        } catch { }
    }

    $cloudWarnings = @()
    if ($meta.cloudAllocEnabled -and $maxCloudBudgetBytes -gt 0) {
        try {
            $remaining = @($cloudList | Where-Object { -not $prunedNames.Contains([string]$_.name) })
            [int64]$remBytes = 0
            foreach ($r in $remaining) { $remBytes += [int64]$r.sizeBytes }
            [int64]$avgB = if ($remaining.Count -gt 0) { [int64][math]::Round([double]$remBytes / [double]$remaining.Count) } else { [int64](Get-Item -LiteralPath $LocalZipPath).Length }
            $cloudWarnings = @(Get-StorageBudgetWarnings -Label "Cloud" -UsedBytes $remBytes -BudgetBytes $maxCloudBudgetBytes -AvgBackupBytes $avgB -AllocPercent ([int]$meta.cloudAllocPercent) -Enabled $true)
        } catch { }
    }

    try {
        $upManifest = Get-BackupZipManifest -ZipPath $LocalZipPath
        if ($upManifest -and $upManifest.ok) {
            Update-CloudBackupsIndexEntry -Config $Config -ProfileId $pidClean -ZipName $zipName -Manifest $upManifest -RemoveNames @($prunedNames)
        } elseif ($prunedNames.Count -gt 0) {
            Update-CloudBackupsIndexEntry -Config $Config -ProfileId $pidClean -RemoveNames @($prunedNames)
        }
    } catch { }

    try {
        [void](Sync-CloudProfileBundle -RootDir $RootDir -Config $Config -ProfileId $pidClean -LatestBackupOverride $zipName)
    } catch { }

    $sizeMB = [math]::Round(((Get-Item -LiteralPath $LocalZipPath).Length) / 1MB, 2)
    return @{
        ok              = $true
        name            = $zipName
        sizeMB          = $sizeMB
        pruned          = $pruned
        storageWarnings = @($cloudWarnings)
        message         = "Uploaded $zipName ($sizeMB MB) to cloud profile '$pidClean'" + $(if ($pruned -gt 0) { " | pruned $pruned old" } else { "" })
    }
}

function Download-CloudProfileBackupZip {
    param([hashtable]$Config, [string]$ProfileId, [string]$ZipName, [string]$DestLocalPath)
    Assert-CloudConfigReady -Config $Config
    $pidClean = Sanitize-CloudSlug -Value $ProfileId -Fallback ""
    if (-not $pidClean) { throw "Profile ID is required." }
    if ($ZipName -notmatch '^[A-Za-z0-9._-]+\.zip$' -or $ZipName.Contains("..")) { throw "Invalid backup filename." }
    $ok = Invoke-CloudDownloadFileRaw -Config $Config -SubKey "profiles/$pidClean/backups/$ZipName" -LocalPath $DestLocalPath
    if (-not $ok) { throw "Cloud backup '$ZipName' was not found for profile '$pidClean'." }
    $sizeMB = [math]::Round(((Get-Item -LiteralPath $DestLocalPath).Length) / 1MB, 2)
    return @{
        ok      = $true
        name    = $ZipName
        sizeMB  = $sizeMB
        path    = $DestLocalPath
        message = "Downloaded $ZipName ($sizeMB MB) from cloud."
    }
}

function Remove-CloudProfileBackupZip {
    param([hashtable]$Config, [string]$ProfileId, [string]$ZipName)
    Assert-CloudConfigReady -Config $Config
    $pidClean = Sanitize-CloudSlug -Value $ProfileId -Fallback ""
    if (-not $pidClean) { throw "Profile ID is required." }
    if ($ZipName -notmatch '^[A-Za-z0-9._-]+\.zip$' -or $ZipName.Contains("..")) { throw "Invalid backup filename." }
    Invoke-CloudDeleteRaw -Config $Config -SubKey "profiles/$pidClean/backups/$ZipName"
    Update-CloudBackupsIndexEntry -Config $Config -ProfileId $pidClean -RemoveNames @($ZipName)
    return @{ ok = $true; message = "Deleted $ZipName from cloud profile '$pidClean'." }
}

function Remove-CloudProfile {
    param([hashtable]$Config, [string]$ProfileId)
    Assert-CloudConfigReady -Config $Config
    $pidClean = Sanitize-CloudSlug -Value $ProfileId -Fallback ""
    if (-not $pidClean) { throw "Profile ID is required." }

    $prefix = ([string]$Config.basePrefix).Trim().Trim('/')
    $prefixLead = if ($prefix) { $prefix + "/" } else { "" }
    $items = @(Invoke-CloudListRaw -Config $Config -SubPrefix "profiles/$pidClean/")
    $deletedKeys = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    $deletedCount = 0

    foreach ($it in $items) {
        $rawKey = ([string]$it.Key).TrimStart('/')
        if (-not $rawKey -or $rawKey.EndsWith('/')) { continue }
        $subKey = if ($prefixLead -and $rawKey.StartsWith($prefixLead, [System.StringComparison]::OrdinalIgnoreCase)) {
            $rawKey.Substring($prefixLead.Length)
        } else {
            $rawKey
        }
        if (-not $subKey -or $deletedKeys.Contains($subKey)) { continue }
        try {
            Invoke-CloudDeleteRaw -Config $Config -SubKey $subKey
            [void]$deletedKeys.Add($subKey)
            $deletedCount++
        } catch { }
    }

    foreach ($knownKey in @("profiles/$pidClean/profile.json", "profiles/$pidClean/profile-bundle.zip")) {
        if (-not $deletedKeys.Contains($knownKey)) {
            try {
                Invoke-CloudDeleteRaw -Config $Config -SubKey $knownKey
                $deletedCount++
            } catch { }
        }
    }

    if ($Config.protocol -eq "webdav") {
        foreach ($dirKey in @("profiles/$pidClean/backups/", "profiles/$pidClean/")) {
            try { Invoke-CloudDeleteRaw -Config $Config -SubKey $dirKey } catch { }
        }
    }

    return @{
        ok               = $true
        deletedProfileId = $pidClean
        deletedObjects   = $deletedCount
        message          = "Deleted cloud profile '$pidClean' ($deletedCount file(s) removed). Local files were untouched."
    }
}

function Invoke-DownloadCloudProfile {
    param(
        [string]$RootDir,
        [hashtable]$Config,
        [string]$ProfileId,
        [string]$TargetProfileId = "",
        [string]$BackupName = "__latest__",
        [bool]$ApplyConfigs = $true,
        [Nullable[bool]]$IncludeManagerConfig = $null,
        [Nullable[bool]]$IncludeGameConfig = $null,
        [Nullable[bool]]$IncludeGameSave = $null,
        [bool]$AutoResolvePorts = $true,
        [bool]$CreateSafetyBackup = $true
    )
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    Assert-CloudConfigReady -Config $Config
    $profilesScript = Join-Path $RootDir "scripts\profiles.ps1"
    if (Test-Path $profilesScript) { . $profilesScript }

    $sourcePid = Sanitize-CloudSlug -Value $ProfileId -Fallback ""
    if (-not $sourcePid -or $sourcePid.Length -lt 2) { throw "Invalid Profile ID." }
    $destPid = if (-not [string]::IsNullOrWhiteSpace($TargetProfileId)) {
        Sanitize-CloudSlug -Value $TargetProfileId -Fallback $sourcePid
    }
    else {
        $sourcePid
    }
    if (-not $destPid -or $destPid.Length -lt 2) { $destPid = $sourcePid }
    $p = Get-ProfilePaths -RootDir $RootDir -ProfileId $destPid

    $wantMgr = if ($null -ne $IncludeManagerConfig) { [bool]$IncludeManagerConfig } else { $ApplyConfigs }
    $wantGame = if ($null -ne $IncludeGameConfig) { [bool]$IncludeGameConfig } else { $ApplyConfigs }
    $wantSave = if ($null -ne $IncludeGameSave) { [bool]$IncludeGameSave } else { (-not [string]::IsNullOrWhiteSpace($BackupName)) }

    $safetyBackup = $null
    $existedLocally = (Test-Path -LiteralPath $p.ProfileJson) -or (Test-Path -LiteralPath $p.ConfigBat)
    if ($CreateSafetyBackup -and $existedLocally -and (Test-Path -LiteralPath $p.SavesDir)) {
        $stage = $null
        try {
            $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
            $safetyBackup = "ark-pre-cloud-pull-$stamp.zip"
            if (-not (Test-Path -LiteralPath $p.BackupsDir)) { New-Item -ItemType Directory -Force -Path $p.BackupsDir | Out-Null }
            $stage = Join-Path $p.BackupsDir "_stage_pull_$stamp"
            $null = Copy-ProfileBackupStage -RootDir $RootDir -ProfileId $destPid -StageDir $stage -IncludeManagerConfig $true -IncludeGameConfig $true -IncludeGameSave $true
            [System.IO.Compression.ZipFile]::CreateFromDirectory($stage, (Join-Path $p.BackupsDir $safetyBackup), [System.IO.Compression.CompressionLevel]::Optimal, $false)
        } catch {
            $safetyBackup = $null
        } finally {
            if ($stage -and (Test-Path -LiteralPath $stage)) { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }

    foreach ($dir in @($p.ProfileDir, $p.BackupsDir, $p.InstanceDir, $p.BinDir, $p.SavedDir, $p.ConfigDir, $p.SavesDir, $p.LogsDir)) {
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    }

    $gotMgr = $false
    $gotGame = $false
    $gotSave = $false
    $gotRemoteCtrl = $false
    $fwDesired = $false
    $fwTailscale = $false
    $mergedModProfiles = 0
    $restoredBackup = $null
    $portNote = ""

    if (-not [string]::IsNullOrWhiteSpace($BackupName)) {
        $targetBackup = $BackupName.Trim()
        if ($targetBackup -eq "__latest__") {
            $bList = @(Get-CloudProfileBackups -Config $Config -ProfileId $sourcePid)
            if ($bList.Count -gt 0) { $targetBackup = $bList[0].name } else { $targetBackup = "" }
        }
        if (-not [string]::IsNullOrWhiteSpace($targetBackup)) {
            $localZip = Join-Path $p.BackupsDir $targetBackup
            if (-not (Test-Path -LiteralPath $localZip)) {
                [void](Download-CloudProfileBackupZip -Config $Config -ProfileId $sourcePid -ZipName $targetBackup -DestLocalPath $localZip)
            }
            $bInspect = Get-BackupZipManifest -ZipPath $localZip
            $doBMgr = ($wantMgr -and [bool]$bInspect.includes.managerConfig)
            $doBGame = ($wantGame -and [bool]$bInspect.includes.gameConfig)
            $doBSave = ($wantSave -and [bool]$bInspect.includes.gameSave)
            if ($doBMgr -or $doBGame -or $doBSave) {
                $extB = Join-Path $p.BackupsDir ("_pull_ext_" + (Get-Date -Format "yyyyMMddHHmmssfff"))
                try {
                    New-Item -ItemType Directory -Force -Path $extB | Out-Null
                    [System.IO.Compression.ZipFile]::ExtractToDirectory($localZip, $extB)
                    $rB = Restore-BackupStageToProfile `
                        -RootDir $RootDir `
                        -ProfileId $destPid `
                        -ExtractedDir $extB `
                        -IncludeManagerConfig $doBMgr `
                        -IncludeGameConfig $doBGame `
                        -IncludeGameSave $doBSave `
                        -AutoResolvePorts $false `
                        -PreserveProfileId $true
                    if ($rB.restoredManagerConfig) { $gotMgr = $true }
                    if ($rB.restoredGameConfig) { $gotGame = $true }
                    if ($rB.restoredGameSave) { $gotSave = $true; $restoredBackup = $targetBackup }
                    if ($rB.restoredRemoteControl) { $gotRemoteCtrl = $true }
                    if ($rB.restoredFirewallDesired) { $fwDesired = $true }
                    if ($rB.restoredFirewallTailscale) { $fwTailscale = $true }
                    $mergedModProfiles += [int]$rB.mergedModProfiles
                } finally {
                    if (Test-Path -LiteralPath $extB) { Remove-Item -LiteralPath $extB -Recurse -Force -ErrorAction SilentlyContinue }
                }
            }
        }
    }

    $needBundleMgr = ($wantMgr -and -not $gotMgr)
    $needBundleGame = ($wantGame -and -not $gotGame)
    $needBundleRemoteOnly = ($wantMgr -and -not $needBundleMgr -and -not $gotRemoteCtrl)
    if ($needBundleMgr -or $needBundleGame -or $needBundleRemoteOnly) {
        $tmpBundle = Join-Path ([System.IO.Path]::GetTempPath()) ("ark-pull-bundle-" + (Get-Date -Format "yyyyMMddHHmmssfff") + ".zip")
        $extDir = Join-Path ([System.IO.Path]::GetTempPath()) ("ark-pull-bundle-ext-" + (Get-Date -Format "yyyyMMddHHmmssfff"))
        try {
            $got = Invoke-CloudDownloadFileRaw -Config $Config -SubKey "profiles/$sourcePid/profile-bundle.zip" -LocalPath $tmpBundle
            if ($got) {
                New-Item -ItemType Directory -Force -Path $extDir | Out-Null
                [System.IO.Compression.ZipFile]::ExtractToDirectory($tmpBundle, $extDir)
                if ($needBundleRemoteOnly) {
                    $srcRc = Join-Path $extDir "remote-control.json"
                    if (Test-Path -LiteralPath $srcRc) {
                        $dstRc = Join-Path $RootDir "manager\remote-control.json"
                        $rcParent = Split-Path -Parent $dstRc
                        if ($rcParent -and -not (Test-Path -LiteralPath $rcParent)) { New-Item -ItemType Directory -Force -Path $rcParent | Out-Null }
                        Copy-Item -LiteralPath $srcRc -Destination $dstRc -Force
                        $gotRemoteCtrl = $true
                    }
                }
                else {
                    $rBun = Restore-BackupStageToProfile `
                        -RootDir $RootDir `
                        -ProfileId $destPid `
                        -ExtractedDir $extDir `
                        -IncludeManagerConfig $needBundleMgr `
                        -IncludeGameConfig $needBundleGame `
                        -IncludeGameSave $false `
                        -AutoResolvePorts $false `
                        -PreserveProfileId $true
                    if ($rBun.restoredManagerConfig) { $gotMgr = $true }
                    if ($rBun.restoredGameConfig) { $gotGame = $true }
                    if ($rBun.restoredRemoteControl) { $gotRemoteCtrl = $true }
                    if ($rBun.restoredFirewallDesired) { $fwDesired = $true }
                    if ($rBun.restoredFirewallTailscale) { $fwTailscale = $true }
                    $mergedModProfiles += [int]$rBun.mergedModProfiles
                }
            }
        } finally {
            if (Test-Path -LiteralPath $tmpBundle) { Remove-Item -LiteralPath $tmpBundle -Force -ErrorAction SilentlyContinue }
            if (Test-Path -LiteralPath $extDir) { Remove-Item -LiteralPath $extDir -Recurse -Force -ErrorAction SilentlyContinue }
        }
    }

    # Ensure profile.json exists and matches destination profileId
    [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $destPid -Meta @{ profileId = $destPid })

    # Auto-resolve port conflicts against other local profiles if requested
    if ($AutoResolvePorts -and (Test-Path -LiteralPath $p.ConfigBat)) {
        $myCfg = Read-ProfileConfigBatMap -ConfigBatPath $p.ConfigBat
        $usedByOthers = [System.Collections.Generic.HashSet[int]]::new()
        foreach ($oid in @(Get-LocalProfileIds -RootDir $RootDir)) {
            if ($oid -eq $destPid) { continue }
            $oc = Read-ProfileConfigBatMap -ConfigBatPath (Get-ProfilePaths -RootDir $RootDir -ProfileId $oid).ConfigBat
            if ($oc["GAME_PORT"] -match '^\d+$') { [void]$usedByOthers.Add([int]$oc["GAME_PORT"]); [void]$usedByOthers.Add([int]$oc["GAME_PORT"] + 1) }
            if ($oc["QUERY_PORT"] -match '^\d+$') { [void]$usedByOthers.Add([int]$oc["QUERY_PORT"]) }
            if ($oc["RCON_PORT"] -match '^\d+$') { [void]$usedByOthers.Add([int]$oc["RCON_PORT"]) }
        }
        $myGp = if ($myCfg["GAME_PORT"] -match '^\d+$') { [int]$myCfg["GAME_PORT"] } else { 7777 }
        $myQp = if ($myCfg["QUERY_PORT"] -match '^\d+$') { [int]$myCfg["QUERY_PORT"] } else { 27015 }
        $myRp = if ($myCfg["RCON_PORT"] -match '^\d+$') { [int]$myCfg["RCON_PORT"] } else { 27020 }
        if ($usedByOthers.Contains($myGp) -or $usedByOthers.Contains($myGp + 1) -or $usedByOthers.Contains($myQp) -or $usedByOthers.Contains($myRp)) {
            $free = Get-NextFreePorts -RootDir $RootDir
            Write-ProfileConfigBatMap -ConfigBatPath $p.ConfigBat -Updates @{
                GAME_PORT  = [string]$free.gamePort
                QUERY_PORT = [string]$free.queryPort
                RCON_PORT  = [string]$free.rconPort
            }
            Set-SimpleIniKey -Path $p.GusPath -Section "ServerSettings" -Key "RCONPort" -Value ([string]$free.rconPort)
            $portNote = " Ports auto-assigned to $($free.gamePort)/$($free.queryPort)/$($free.rconPort) to avoid conflicts."
        }
    }

    [void](Sync-ProfileInstance -RootDir $RootDir -ProfileId $destPid)

    $st = Read-ManagerState -RootDir $RootDir
    $st.activeProfileId = $destPid
    [void](Write-ManagerState -RootDir $RootDir -State $st)

    $parts = [System.Collections.Generic.List[string]]::new()
    $restoredCats = [System.Collections.Generic.List[string]]::new()
    if ($gotMgr) {
        $mLabel = "Manager Config"
        if ($mergedModProfiles -gt 0) { $mLabel += " (+$mergedModProfiles mod profile$(if ($mergedModProfiles -eq 1) { '' } else { 's' }) merged)" }
        $parts.Add($mLabel)
        $restoredCats.Add("managerConfig")
    }
    if ($gotGame) { $parts.Add("Game Config"); $restoredCats.Add("gameConfig") }
    if ($gotSave) {
        $parts.Add("save ($restoredBackup)")
        $restoredCats.Add("gameSave")
        [void](Write-ProfileMeta -RootDir $RootDir -ProfileId $destPid -Meta @{
            lastRestoredBackup = @{
                name       = [string]$restoredBackup
                source     = "cloud"
                restoredAt = (Get-Date).ToString("o")
                categories = @($restoredCats)
            }
        })
    }
    $summary = if ($parts.Count -gt 0) { $parts -join " + " } else { "profile folder" }
    $safetyNote = if ($safetyBackup) { " Safety copy: $safetyBackup." } else { "" }
    $srcNote = if ($sourcePid -ne $destPid) { " from cloud '$sourcePid'" } else { "" }
    return @{
        ok                        = $true
        profileId                 = $destPid
        sourceProfileId           = $sourcePid
        safetyBackup              = $safetyBackup
        restoredConfigs           = [bool]($gotMgr -or $gotGame)
        restoredBackup            = $restoredBackup
        restoredCategories        = @($restoredCats)
        restoredFirewallDesired   = [bool]$fwDesired
        restoredFirewallTailscale = [bool]$fwTailscale
        mergedModProfiles         = [int]$mergedModProfiles
        message                   = "Downloaded profile '$destPid'$srcNote ($summary) and switched to it!$portNote$safetyNote"
    }
}
