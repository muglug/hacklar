# Authentication and authorization

## Example sign-in

Run `make migrate` before starting the server or queue worker. The example serves an escaped HTML page at `/` alongside the JSON user endpoints. Set `EXAMPLE_PASSWORD_HASH` to a bcrypt digest to enable the example admin account. Over HTTPS, post a JSON password to `/login` with the header `X-Lara-Login: 1`. The response sets a secure, HTTP-only session cookie and returns the CSRF token. Send the cookie to `/me` to read the identity and include the token in `X-CSRF-Token` when posting to `/logout`. Each peer address has a sign-in bucket with capacity for fifteen attempts that refills steadily over five minutes. Behind a reverse proxy, set `TRUSTED_PROXIES` to the comma-separated addresses or CIDRs of the proxies you operate. The framework walks the forwarded address chain from the trusted peer. Configure the proxy to overwrite the inbound forwarded host and protocol with single values. By default the limiter uses the socket peer address.

Browser visitors who request HTML at `/me` are redirected to a session-backed sign-in form. The form validates its CSRF token, rotates the session on success and returns the visitor to their original local URL. Authenticated requests to `/me` return the current CSRF token in the `X-CSRF-Token` response header. JSON callers can continue using the login header and JSON response.

Include `"remember": true` in the login JSON to receive a separate, revocable 400-day cookie. A subsequent GET or HEAD can restore an expired two-hour session and returns the current CSRF token in `X-CSRF-Token`. Concurrent restores use the same live session. Logout revokes that device's remembered login. Password reset revokes all sessions and remembered logins for the account.

## Registration and password recovery

Account email uses the configured mailer; see [Mail and notifications](mail-and-notifications.md).

The example follows Laravel's starter kits. Post `email`, `password` and `password_confirmation` to `/register` with `X-Lara-Login: 1` to create an account and sign in; the `Registered` event sends Laravel's signed `VerifyEmail` link, which marks the address verified when opened in that session. `/email/verification-notification` sends another link. Post an email to `/forgot-password` for Laravel's `ResetPassword` link, stored in `password_reset_tokens` by the password broker; the reply is a generic 202 either way. Each link expires after 60 minutes and can be requested once a minute. Post `email`, `token`, `password` and `password_confirmation` to `/reset-password` to finish. A successful reset revokes all sessions, remembered logins and pending email changes for the account through a `PasswordReset` listener. Sign in at `/login` with the same header and a JSON object containing `email` and `password`.

The sign-in page links to account creation and password recovery. Both browser flows bind their forms to the session and deliver an email with HTML and plain-text instructions. Existing JSON endpoints accept the same request bodies. The reset email opens an XHP form after checking its token. `CsrfProtection` supports session-bound form tokens, the `X-CSRF-Token` and `X-XSRF-Token` headers, and secure Fetch Metadata. Use `GET /csrf-cookie` for the browser token. `RequestGuard` resolves a principal from the whole request. Place `RequireVerifiedEmail` after authentication to require a verified account. The XHP settings page at `/account` offers password-confirmed sign-out from other devices and email changes confirmed at the new address.

Set `BCRYPT_ROUNDS` to configure password hashing cost (default 12). A successful password login upgrades a digest with an outdated cost. Signed-in email accounts can post `current_password`, `password` and `password_confirmation` to `/account/password` with their session and CSRF token. A successful change rotates the session.

## Session guards

Use `SessionGuard<TUser>` to resolve a typed user from a browser session through an application-provided lookup. It memoizes the lookup for the current request and checks the user still exists before allowing access. Protected handlers can read the loaded value with `Request::user<TUser>()`. The example shares that guard across sign-in and account views, uploads, private profiles, and real-time subscriptions.

To handle credentials through the guard, call `SessionGuard::withProvider()` with a typed asynchronous `UserProvider<TUser>` and a function that returns the user's principal. `validate()` checks credentials. `once()` and `onceUsingId()` authenticate the current request without creating a session. `attempt()`, `attemptWhen()`, `login()`, and `logout()` return responses carrying session cookies. A rejected credential attempt returns `null`. Return the response after the surrounding database transaction has committed. The guard publishes the rotated request identity and cookies at commit.

Use `AuthManager<TUser>` for applications with multiple named guards. Register driver and provider factories with `extend()` and `provider()`. Use `viaRequest()` for a callback that resolves a user from the request. `Authenticate::handle()` checks the configured guards in the supplied order and selects the first authenticated guard for that request. Use `guard(null, $request)` to resolve that selection in a downstream handler. Typed callback guards expose `validateRequest()` to check a request's credentials.

`AuthManager::database()` configures a session guard with a database user provider and a typed `GenericUser`. Set the lookup columns, identifier, and password column for each provider. Use `sessionGuard()` for credential login and logout. Password upgrades use the injected hasher and update the stored hash only when it still matches the one verified at login.

For generated model users, configure `AuthManager<TUser>::withEloquentProviders()` with a model query factory, typed lookup columns, and an unencrypted string password column. The provider uses the model's single persisted primary key and applies its scopes on the writer connection. Password upgrades use a scoped conditional update and preserve unrelated changes to the attached model.

Attach a `Dispatcher<SessionGuardEvent<TUser>>` with `SessionGuard::setDispatcher()` to observe credential attempts, validation, rejection, authentication, login, and logout. Login and logout listeners see the final state after the outer database transaction commits. A restored remember cookie emits a remembered login, and a session read emits at most one authentication event for that request's session version.

## Stateless tokens and signed links

For stateless API access, run `token:issue PRINCIPAL TTL_SECONDS` and send the returned token in the Authorization bearer header to `/api/me`. Save the separate ID for `token:revoke ID`. The database stores a digest of the token. For expiring share links, set `APP_URL` to the public origin and configure `APP_KEY`. An authenticated GET to `/profile/share` issues a five-minute link. The recipient can open that link without a session. The signature covers the origin, path, expiration, and query parameters.

Use `RequestGuard::forUser` or `TokenGuard::forUser` to resolve a typed principal for stateless routes. Handlers and authorization policies can read that value with `Request::user<T>()`. The guard also exposes the principal's string identifier through `Request::$principal`.

## Social login

Social login supports GitHub, Google, Microsoft, and application-defined OAuth providers. Set a provider's `*_CLIENT_ID` and `*_CLIENT_SECRET`, configure its callback as `APP_URL/auth/<provider>/callback`, and open `/auth/<provider>` over HTTPS. The callback checks a browser-bound, single-use state and uses PKCE when exchanging the authorization code. The browser login page shows enabled providers. Applications can supply additional scopes and authorization parameters to `SocialLogin::redirect` and a `principal` callback for organization checks or local account lookup. By default the session identity uses the provider and its stable subject. Email-password accounts have separate identities. Run `auth:prune` to remove expired session and OAuth state rows.

An explicit `principal` callback can inspect `SocialProfile['verified_email']` when linking accounts. GitHub requires a granted email scope and a primary verified address. Google supplies addresses it can vouch for through Gmail or a Google Workspace domain. Applications can opt into `SocialEmailSource::MICROSOFT` to use email metadata from a validated Microsoft OpenID Connect exchange. In the example, set `MICROSOFT_VERIFIED_EMAIL=true` to enable that exchange and choose a tenant ID, `organizations`, `consumers`, or `common` through `MICROSOFT_TENANT`. For a work or school address, configure the Microsoft application's `xms_edov` claim. Custom providers can supply their own verification callback. Use `SocialLogin::providerPrincipal` to retain the original provider identity when the application has no matching local account. [Microsoft ID token claims](https://learn.microsoft.com/en-us/entra/identity-platform/id-token-claims-reference)

## Authorization

Use `Gate<T>` to share a typed authorization policy across handlers.

For asynchronous policies, define an `Ability<TUser, TResource>`. Its callback receives the user (null for a guest) and the resource, and returns either null to allow the action or an `HttpError` with a public denial status and message. An optional before callback can grant or deny an operation before the policy queries the database. Use `allows` for a boolean decision in a view and `authorize` to enforce the decision in a handler.

## Rate limiting

Sign-in is throttled with Laravel's `Illuminate\Cache\RateLimiter` over the default cache store: 15 attempts per address every five minutes, after which the login route responds 429 with `Retry-After` and `X-RateLimit-*` headers. Account emails are limited to 20 requests per address every five minutes and 3 reset emails per address every 15 minutes. Point the cache at Redis (`CACHE_STORE=redis`) to share counters between servers; expired counters disappear with their cache entries, so there is nothing to prune. Routes can use Laravel's `ThrottleRequests` middleware with `RateLimiter::for()` named limits.

Use `Illuminate\Routing\Middleware\ThrottleRequestsWithRedis` with the core `Illuminate\Cache\RateLimiter` and a `RedisManager` for atomic fixed-window route throttling. Use `using($name)` for a named limiter or `with($maxAttempts, $decayMinutes, $prefix)` for an inline limit.

Use `DurationLimiter::block()` to wait asynchronously for a Redis slot, or `blockWith()` to run an async callback and receive its typed result. Both take the timeout in seconds and the retry delay in milliseconds. An exhausted wait throws `LimiterTimeoutException`.

[Back to the documentation index](README.md)
