namespace Hacklar;

use namespace HH\Lib\{Regex, SecureRandom, Str};
type FormFeedback =
    shape('errors' => dict<string, string>, 'old' => dict<string, string>);

final class BrowserForm {
    private string $cookie;
    public function __construct(
        private \Illuminate\Database\Connection $db,
        private string $page,
        private keyset<string> $remember,
    ) {
        invariant(
            Regex\matches($page, re'#^/(?:[A-Za-z0-9_-]+/)*[A-Za-z0-9_-]*$#D'),
            'Expected application form path',
        );
        $this->cookie =
            '__Host-form-'.Str\slice(\hash('sha256', $page) as string, 0, 16);
    }

    public async function submit(
        \Illuminate\Http\Request $request,
        \HackCompat\Handler $next,
    ): Awaitable<\Illuminate\Http\Response> {
        $accept = Str\lowercase($request->headers['accept'] ?? '');
        if (
            ($request->headers['x-inertia'] ?? '') !== 'true' &&
            (
                !Str\contains($accept, 'text/html') ||
                Str\contains($accept, 'application/json')
            )
        )
            return await $next($request);
        try {
            $response = await $next($request);
        } catch (\Illuminate\Validation\ValidationException $error) {
            return await $this->failed($request, $error);
        }
        // The routing pipeline renders a failed validation to a response
        // that carries the exception.
        $error = $response->exception;
        if ($error is \Illuminate\Validation\ValidationException)
            return await $this->failed($request, $error);
        if ($response->status < 200 || $response->status >= 300)
            return $response;
        $response->status = 303;
        $response->body = '';
        $response->headers['Location'] = $this->page;
        return $response;
    }

    private async function failed(
        \Illuminate\Http\Request $request,
        \Illuminate\Validation\ValidationException $error,
    ): Awaitable<\Illuminate\Http\Response> {
        $old = dict[];
        $input = $request->array();
        foreach ($this->remember as $name) {
            $value = $input[$name] ?? null;
            if (
                $value is int ||
                ($value is string && Str\length($value) <= 4096)
            )
                $old[$name] = (string)$value;
        }
        $errors = dict[];
        foreach ($error->errors() as $name => $messages)
            $errors[$name] = $messages[0];
        $token = SecureRandom\string(64, '0123456789abcdef');
        $json = \json_encode(shape('errors' => $errors, 'old' => $old))
            as string;
        await \Hacklar\Writes::insert(
            $this->db,
            'lara_form_flash',
            vec[dict[
                'id' => \hash('sha256', $token) as string,
                'page' => $this->page,
                'contents' => $json,
                'expires' => \time() + 300,
            ]],
        );
        return new \Illuminate\Http\Response('', 303, dict[
            'Location' => $this->page,
            'Cache-Control' => 'no-store',
            'Set-Cookie' => $this->cookie.
                '='.
                $token.
                '; Path=/; Secure; HttpOnly; SameSite=Lax; Max-Age=300',
        ]);
    }

    private static function fields(mixed $input): dict<string, string> {
        $result = dict[];
        foreach (($input as dict<_, _>) as $field => $value)
            $result[$field as string] = $value as string;
        return $result;
    }

    public async function pull(
        \Illuminate\Http\Request $request,
    ): Awaitable<?\Hacklar\FormFeedback> {
        $token = $request->cookies[$this->cookie] ?? null;
        if (
            $request->method !== 'GET' ||
            $request->path !== $this->page ||
            $token is null ||
            !Regex\matches($token, re'/^[a-f0-9]{64}$/D')
        ) return null;
        $id = \Hacklar\Sql::value(\hash('sha256', $token) as string);
        $json = await $this->db->transaction(
            async $tx ==> {
                $sql = \Hacklar\Sql::raw(
                    'SELECT contents FROM lara_form_flash WHERE id = ',
                )
                    ->then($id)
                    ->then(\Hacklar\Sql::raw(' AND page = '))
                    ->then(\Hacklar\Sql::value($this->page))
                    ->then(\Hacklar\Sql::raw(' AND expires > '))
                    ->then(\Hacklar\Sql::value(\time()));
                if ($tx->dialect() === \Hacklar\Dialect::MYSQL)
                    $sql = $sql->then(\Hacklar\Sql::raw(' FOR UPDATE'));
                $row = (await $tx->execute($sql))['rows'][0] ?? null;
                if ($row is null) return null;
                await $tx->execute(
                    \Hacklar\Sql::raw('DELETE FROM lara_form_flash WHERE id = ')
                        ->then($id),
                );
                return ($row['contents'] ?? null) as string;
            },
            1,
            $this->db->dialect() === \Hacklar\Dialect::SQLITE,
        );
        if ($json is null) return null;
        $data = self::decode($json);
        return shape(
            'errors' => self::fields($data['errors'] ?? null),
            'old' => self::fields($data['old'] ?? null),
        );
    }

    private static function decode(string $json): dict<arraykey, mixed> {
        return \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS)
            as dict<_, _>;
    }
}
