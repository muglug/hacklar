namespace Illuminate\Broadcasting\Broadcasters;

use namespace HH\Lib\{C, Dict, Str};
use type Illuminate\Contracts\Broadcasting\{
    Broadcaster as BroadcasterContract,
    HasBroadcastChannel,
};
use type Illuminate\Http\Request;

/**
 * A channel authorizer: it receives the request's user (null for a guest)
 * and the channel name's {parameters}, by name. It returns false to deny,
 * null to let the next matching channel decide, or a truthy value (true, or
 * a presence channel's user info) to allow.
 */
type ChannelAuthorizer = (function(
    ?nonnull,
    dict<string, string>,
): Awaitable<mixed>);

// Laravel's channel options: the guards that authenticate the channel.
type ChannelOptions = shape(?'guards' => vec<string>);

// Resolves the user payload of a Pusher user-authentication request.
type AuthenticatedUserResolver = (function(Request): Awaitable<mixed>);

/**
 * Laravel's base broadcaster: channel authorization. Hack differences:
 * - Channel callbacks receive the user and a dict of the channel name's
 *   parameters, where Laravel passes them positionally and reflects on the
 *   callback's parameter types to bind route models; neither implicit nor
 *   explicit model binding is ported. Class-based channels (a class name
 *   with a join() method) are not ported.
 * - The guards option is kept but each channel reads the request's user
 *   (Laravel's $request->user($guard) has no Hack equivalent).
 * - Authorization failures throw Hacklar\HttpError(403), the counterpart of
 *   Symfony's AccessDeniedHttpException.
 */
abstract class Broadcaster implements BroadcasterContract {
    // The callback to resolve the authenticated user information.
    protected ?AuthenticatedUserResolver $authenticatedUserCallback = null;

    // The registered channel authenticators.
    protected dict<string, ChannelAuthorizer> $channels = dict[];

    // The registered channel options.
    protected dict<string, ChannelOptions> $channelOptions = dict[];

    // Resolve the authenticated user payload for the incoming connection request.
    public async function resolveAuthenticatedUser(
        Request $request,
    ): Awaitable<mixed> {
        $callback = $this->authenticatedUserCallback;
        if ($callback is nonnull) return await $callback($request);
        return null;
    }

    // Register the user retrieval callback used to authenticate connections.
    public function resolveAuthenticatedUserUsing(
        AuthenticatedUserResolver $callback,
    ): void {
        $this->authenticatedUserCallback = $callback;
    }

    // Register a channel authenticator.
    public function channel(
        \Illuminate\Broadcasting\ChannelName $channel,
        ChannelAuthorizer $callback,
        ChannelOptions $options = shape(),
    ): this {
        $pattern = $channel is HasBroadcastChannel
            ? $channel->broadcastChannelRoute()
            : $channel;
        $this->channels[$pattern] = $callback;
        $this->channelOptions[$pattern] = $options;
        return $this;
    }

    // Authenticate the incoming request for a given channel.
    protected async function verifyUserCanAccessChannel(
        Request $request,
        string $channel,
    ): Awaitable<mixed> {
        foreach ($this->channels as $pattern => $callback) {
            if (!$this->channelNameMatchesPattern($channel, (string)$pattern))
                continue;
            $parameters =
                $this->extractAuthParameters((string)$pattern, $channel);
            $result = await $callback(
                $this->retrieveUser($request, $channel),
                $parameters,
            );
            if ($result === false) throw self::accessDenied();
            if (self::truthy($result))
                return
                    await $this->validAuthenticationResponse($request, $result);
        }
        throw self::accessDenied();
    }

    // Extract the parameters from the given pattern and channel.
    protected function extractAuthParameters(
        string $pattern,
        string $channel,
    ): dict<string, string> {
        return Dict\filter_keys(
            $this->extractChannelKeys($pattern, $channel),
            $key ==> !\is_numeric($key),
        )
            |> Dict\map_keys($$, $key ==> (string)$key);
    }

    // Extract the channel keys from the incoming channel name.
    protected function extractChannelKeys(
        string $pattern,
        string $channel,
    ): dict<arraykey, string> {
        $regex = '/^'.
            (string)\preg_replace('/\{(.*?)\}/', '(?<$1>[^\.]+)', $pattern).
            '/';
        $keys = null;
        \preg_match_with_matches($regex, $channel, inout $keys);
        $matches = dict[];
        foreach (($keys ?? dict[]) as $key => $value)
            $matches[$key] = (string)$value;
        return $matches;
    }

    // Format the channel array into an array of strings.
    protected function formatChannels(vec<string> $channels): vec<string> {
        return $channels;
    }

    // Retrieve the authenticated user using the configured guard (if any).
    protected function retrieveUser(
        Request $request,
        /* HAKANA_IGNORE[UnusedParameter] Laravel reads the channel's guards. */
        string $channel,
    ): ?nonnull {
        return $request->user<nonnull>();
    }

    // Retrieve options for a certain channel.
    protected function retrieveChannelOptions(string $channel): ChannelOptions {
        foreach ($this->channelOptions as $pattern => $options) {
            if (!$this->channelNameMatchesPattern($channel, (string)$pattern))
                continue;
            return $options;
        }
        return shape();
    }

    // Check if the channel name from the request matches a pattern from registered channels.
    protected function channelNameMatchesPattern(
        string $channel,
        string $pattern,
    ): bool {
        $pattern = Str\replace($pattern, '.', '\.');
        $regex = '/^'.
            (string)\preg_replace('/\{(.*?)\}/', '([^\.]+)', $pattern).
            '$/';
        return \preg_match($regex, $channel) === 1;
    }

    // Get all of the registered channels.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getChannels(
    ): \Illuminate\Support\Collection<string, ChannelAuthorizer> {
        return new \Illuminate\Support\Collection(
            Dict\map_keys($this->channels, $key ==> (string)$key),
        );
    }

    // The identifier a presence channel reports for the user.
    protected static function broadcastIdentifier(?nonnull $user): string {
        if ($user is \HackCompat\Broadcasting\BroadcastIdentifiable)
            return $user->getAuthIdentifierForBroadcasting();
        if ($user is \Illuminate\Contracts\Auth\Authenticatable)
            return $user->getAuthIdentifier();
        if ($user is arraykey) return (string)$user;
        throw self::accessDenied();
    }

    // The request's channel_name input, or null when it is not a string.
    protected static function channelName(Request $request): ?string {
        $name = $request->input('channel_name');
        return $name is string ? $name : null;
    }

    protected static function accessDenied(): \Hacklar\HttpError {
        return new \Hacklar\HttpError(403, 'Forbidden');
    }

    // PHP truthiness of a channel callback's result.
    private static function truthy(mixed $result): bool {
        if ($result is null || $result === false) return false;
        if (
            $result === 0 ||
            $result === 0.0 ||
            $result === '' ||
            $result === '0'
        )
            return false;
        if ($result is Container<_>) return !C\is_empty($result);
        return true;
    }

}
