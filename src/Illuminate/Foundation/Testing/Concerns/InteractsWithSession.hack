namespace Illuminate\Foundation\Testing\Concerns;

use namespace HH\Lib\C;
use type Illuminate\Http\Request;
use type Illuminate\Session\{SessionManager, Store};

/**
 * Laravel's session helpers for tests. Laravel puts the data in the
 * application's session store at once. Here a session store is built per
 * request, so the data is kept until the next request, then written to a
 * session from the container's SessionManager whose cookie is sent with
 * that request and the ones after it. The cookie is sent unencrypted.
 */
trait InteractsWithSession {
    require extends \HackCompat\Testing\TestCase;

    // Provided by InteractsWithTestCaseLifecycle.
    abstract public function app(): \Illuminate\Foundation\Application;

    protected dict<string, mixed> $pendingSessionData = dict[];
    protected bool $pendingSessionFlush = false;
    protected bool $pendingSessionStart = false;
    protected ?(string, string) $testSessionCookie = null;

    // Provided by MakesHttpRequests.
    abstract public function latestRequest(): ?Request;

    // Set the session to the given array.
    public function withSession(dict<string, mixed> $data): this {
        return $this->session($data);
    }

    // Set the session to the given array.
    public function session(dict<string, mixed> $data): this {
        foreach ($data as $key => $value)
            $this->pendingSessionData[$key] = $value;
        return $this;
    }

    // Start a session for the next request even without session data.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function startSession(): this {
        $this->pendingSessionStart = true;
        return $this;
    }

    // Flush all of the current session data.
    public function flushSession(): this {
        $this->pendingSessionData = dict[];
        $this->pendingSessionFlush = true;
        return $this;
    }

    // The session the last request ended with, if it had one.
    public function sessionStore(): ?Store {
        return $this->latestRequest()?->session;
    }

    // Forget the pending session data and the test session's cookie.
    protected function flushSessionState(): void {
        $this->pendingSessionData = dict[];
        $this->pendingSessionFlush = false;
        $this->pendingSessionStart = false;
        $this->testSessionCookie = null;
    }

    // Write the pending session data and send the test session's cookie.
    protected async function applySessionToRequest(
        Request $request,
    ): Awaitable<void> {
        $pending = $this->pendingSessionData;
        $flush = $this->pendingSessionFlush;
        $start = $this->pendingSessionStart && $this->testSessionCookie is null;
        $this->pendingSessionData = dict[];
        $this->pendingSessionFlush = false;
        $this->pendingSessionStart = false;
        $cookie = $this->testSessionCookie;
        if (
            (C\is_empty($pending) && !$flush && !$start) ||
            !$this->app()->bound<SessionManager>()
        ) {
            if ($cookie is nonnull) $request->cookies[$cookie[0]] = $cookie[1];
            return;
        }
        $manager = $this->app()->get<SessionManager>();
        $store = $manager->buildSession($manager->driver());
        $store->setId($cookie[1] ?? null);
        await $store->start();
        if ($flush) $store->flush();
        if (!C\is_empty($pending)) $store->put($pending);
        await $store->save();
        $cookie = tuple($store->getName(), $store->getId());
        $this->testSessionCookie = $cookie;
        $request->cookies[$cookie[0]] = $cookie[1];
    }
}
