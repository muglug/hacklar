namespace Hacklar;
abstract final class FormToken {
    public static function issue(\Illuminate\Http\Request $request): string {
        $session = $request->session as nonnull;
        $token = self::current($request);
        if ($token is null) {
            $token = \bin2hex(\HH\Lib\SecureRandom\string(32)) as string;
            $session->put('_token', $token);
        }
        return $token;
    }
    public static function current(\Illuminate\Http\Request $request): ?string {
        $token = $request->session?->get('_token');
        return $token is string ? $token : null;
    }
    public static function clear(\Illuminate\Http\Request $request): void {
        $request->session?->regenerateToken();
    }
    public static function verify(\Illuminate\Http\Request $request): void {
        $known = self::current($request);
        if (
            $known is null ||
            !\Illuminate\Foundation\Http\Middleware\PreventRequestForgery::matches(
                $request,
                $known,
            )
        )
            throw new \Hacklar\HttpError(403, 'Invalid form token');
    }
}
