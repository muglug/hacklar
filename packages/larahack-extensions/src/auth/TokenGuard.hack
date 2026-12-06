namespace Lara;

use namespace HH\Lib\{Regex, SecureRandom, Str};
final class ApiTokens {
    public function __construct(private \Lara\Executor $db) {}
    public async function issue(
        string $principal,
        int $ttl,
    ): Awaitable<shape('id' => string, 'token' => string)> {
        invariant(
            $principal !== '' && $ttl > 0 && $ttl <= \PHP_INT_MAX - \time(),
            'Expected a principal and a positive token lifetime',
        );
        $id = \bin2hex(SecureRandom\string(16)) as string;
        $token = \bin2hex(SecureRandom\string(32)) as string;
        await \Lara\Writes::insert(
            $this->db,
            'lara_api_tokens',
            vec[dict[
                'id' => $id,
                'digest' => \hash('sha256', $token) as string,
                'principal' => $principal,
                'expires' => \time() + $ttl,
            ]],
        );
        return shape('id' => $id, 'token' => $token);
    }
    public async function resolve(string $token): Awaitable<?string> {
        $result = await $this->db->execute(
            \Lara\Sql::raw(
                'SELECT principal FROM lara_api_tokens WHERE digest = ',
            )
                ->then(\Lara\Sql::value(\hash('sha256', $token) as string))
                ->then(\Lara\Sql::raw(' AND expires > '))
                ->then(\Lara\Sql::value(\time())),
        );
        return ($result['rows'][0]['principal'] ?? null) as ?string;
    }
    public async function revoke(string $id): Awaitable<bool> {
        $result = await $this->db->execute(
            \Lara\Sql::raw('DELETE FROM lara_api_tokens WHERE id = ')->then(
                \Lara\Sql::value($id),
            ),
        );
        return $result['affected'] === 1;
    }
}
