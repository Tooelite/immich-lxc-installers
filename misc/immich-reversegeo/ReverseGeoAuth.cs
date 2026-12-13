// SPDX-License-Identifier: MIT
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.DependencyInjection;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System;

[assembly: HostingStartup(typeof(AuthStartup))]
public sealed class AuthStartup : IHostingStartup, IStartupFilter
{
    public void Configure(IWebHostBuilder builder) =>
        builder.ConfigureServices(services => services.AddSingleton<IStartupFilter>(this));

    public Action<IApplicationBuilder> Configure(Action<IApplicationBuilder> next) => app =>
    {
        app.UseOptionalBasicAuth();
        next(app);
    };
}
internal static class StartupHook
{
    public static void Initialize()
    {
        Environment.SetEnvironmentVariable("ASPNETCORE_HOSTINGSTARTUPASSEMBLIES", "ReverseGeoAuth");
        Environment.SetEnvironmentVariable("ASPNETCORE_PREVENTHOSTINGSTARTUP", "false");
        Environment.SetEnvironmentVariable("ASPNETCORE_HOSTINGSTARTUPEXCLUDEASSEMBLIES", "");
    }
}

internal static class OptionalBasicAuth
{
    private const int Iterations = 600000;

    // Invoked only by the setup script. Never pass the password on the command line.
    public static int Main()
    {
        var password = Console.ReadLine();
        if (string.IsNullOrEmpty(password) || Encoding.UTF8.GetByteCount(password) > 3000)
        {
            return 1;
        }
        var salt = RandomNumberGenerator.GetBytes(16);
        var key = Rfc2898DeriveBytes.Pbkdf2(password, salt, Iterations, HashAlgorithmName.SHA256, 32);
        Console.WriteLine(Convert.ToHexString(salt) + Convert.ToHexString(key));
        return 0;
    }

    public static void UseOptionalBasicAuth(this IApplicationBuilder app)
    {
        var user = Environment.GetEnvironmentVariable("REVERSEGEO_AUTH_USER");
        var hash = Environment.GetEnvironmentVariable("REVERSEGEO_AUTH_HASH");
        var flag = Environment.GetEnvironmentVariable("REVERSEGEO_AUTH_ENABLED");
        // Preserve the original behavior for installations without an explicit flag.
        var enabled = user is not null || hash is not null;
        if (flag is not null && !bool.TryParse(flag, out enabled))
        {
            throw new InvalidOperationException("REVERSEGEO_AUTH_ENABLED must be true or false.");
        }

        if (!enabled)
        {
            return;
        }

        if (string.IsNullOrWhiteSpace(user) || user.Contains(':') || hash?.Length != 96)
        {
            throw new InvalidOperationException("Invalid ReverseGeo Basic Auth configuration.");
        }

        // 16-byte salt followed by a 32-byte PBKDF2-SHA256 verifier.
        var record = Convert.FromHexString(hash);
        var prefix = Encoding.UTF8.GetBytes(user + ":");
        var key = RandomNumberGenerator.GetBytes(32);
        byte[]? verified = null;

        bool Accepts(string? header)
        {
            if (!AuthenticationHeaderValue.TryParse(header, out var auth) ||
                !auth.Scheme.Equals("Basic", StringComparison.OrdinalIgnoreCase) ||
                string.IsNullOrEmpty(auth.Parameter) || auth.Parameter.Length > 4096)
            {
                return false;
            }

            Span<byte> data = stackalloc byte[3072];
            if (!Convert.TryFromBase64String(auth.Parameter, data, out var n) ||
                n <= prefix.Length || !data[..n].StartsWith(prefix))
            {
                return false;
            }

            // Avoid repeating the expensive derivation for each asset or circuit request.
            var tag = HMACSHA256.HashData(key, data[..n]);
            var cached = Volatile.Read(ref verified);
            if (cached != null && CryptographicOperations.FixedTimeEquals(tag, cached))
            {
                return true;
            }

            var actual = Rfc2898DeriveBytes.Pbkdf2(data[prefix.Length..n], record.AsSpan(0, 16),
                Iterations, HashAlgorithmName.SHA256, 32);
            if (!CryptographicOperations.FixedTimeEquals(actual, record.AsSpan(16)))
            {
                return false;
            }
            Volatile.Write(ref verified, tag);
            return true;
        }

        app.Use(async (context, next) =>
        {
            if (!Accepts(context.Request.Headers.Authorization))
            {
                context.Response.StatusCode = StatusCodes.Status401Unauthorized;
                context.Response.Headers.WWWAuthenticate = "Basic realm=\"ReverseGeo\", charset=\"UTF-8\"";
                return;
            }
            await next(context);
        });
    }
}
