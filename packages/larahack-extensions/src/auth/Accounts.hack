namespace Lara;

use namespace HH\Lib\{SecureRandom, Str};
enum AccountAction: string {
    VERIFY = 'verify';
    RESET = 'reset';
}

final class Accounts {
    public function __construct(private \Illuminate\Database\Connection $db) {}
    public static function email(mixed $value): string {
        if (!($value is string))
            throw new \Lara\HttpError(422, 'Expected an email address');
        $email = Str\lowercase(Str\trim($value));
        if (
            Str\length($email) > 254 ||
            \filter_var($email, \FILTER_VALIDATE_EMAIL) === false
        ) throw new \Lara\HttpError(422, 'Invalid email address');
        return $email;
    }

    // Issuing a new token for an account supersedes the previous token.
    public async function issue(
        \Lara\AccountAction $action,
        string $email,
    ): Awaitable<?string> {
        $id = \hash('sha256', $email) as string;
        return await $this->db->transaction(
            async $tx ==> {
                if ($action === \Lara\AccountAction::VERIFY) {
                    await $tx->execute(
                        \Lara\Sql::raw('INSERT INTO lara_accounts (id) VALUES ')
                            ->then(\Lara\Sql::value($id)->parens())
                            ->then(
                                $tx->dialect() === \Lara\Dialect::MYSQL
                                    ? \Lara\Sql::raw(
                                        ' ON DUPLICATE KEY UPDATE id = id',
                                    )
                                    : \Lara\Sql::raw(
                                        ' ON CONFLICT(id) DO NOTHING',
                                    ),
                            ),
                    );
                }
                $token = SecureRandom\string(64, '0123456789abcdef');
                $result = await $tx->execute(
                    \Lara\Sql::raw('UPDATE lara_accounts SET token_hash = ')
                        ->then(
                            \Lara\Sql::value(\hash('sha256', $token) as string),
                        )
                        ->then(\Lara\Sql::raw(', expires = '))
                        ->then(\Lara\Sql::value(\time() + 1800))
                        ->then(\Lara\Sql::raw(' WHERE id = '))
                        ->then(\Lara\Sql::value($id))
                        ->then(
                            $action === \Lara\AccountAction::VERIFY
                                ? \Lara\Sql::raw(' AND password_hash IS NULL')
                                : \Lara\Sql::raw(
                                    ' AND password_hash IS NOT NULL',
                                ),
                        ),
                );
                return $result['affected'] === 1 ? $token : null;
            },
            1,
            $this->db->dialect() === \Lara\Dialect::SQLITE,
        );
    }

    public async function finish(
        \Lara\AccountAction $action,
        string $email,
        mixed $token,
        mixed $password,
    ): Awaitable<void> {
        $password = self::newPassword($password);
        $where = self::tokenWhere($action, $email, $token);
        await $this->checkToken($action, $email, $token);
        $hash = \Lara\Hashing::configured()->make($password);
        await $this->db->transaction(
            async $tx ==> {
                $result = await $tx->execute(
                    \Lara\Sql::raw('UPDATE lara_accounts SET password_hash = ')
                        ->then(\Lara\Sql::value($hash))
                        ->then(\Lara\Sql::raw(
                            ', token_hash = NULL, expires = NULL',
                        ))
                        ->then($where)
                        ->then(\Lara\Sql::raw(' AND expires > '))
                        ->then(\Lara\Sql::value(\time())),
                );
                if ($result['affected'] !== 1)
                    throw new \Lara\HttpError(422, 'Invalid or expired token');
                await self::revokeSessions($tx, $email);
            },
            1,
            $this->db->dialect() === \Lara\Dialect::SQLITE,
        );
    }

    public async function checkToken(
        \Lara\AccountAction $action,
        string $email,
        mixed $token,
    ): Awaitable<void> {
        $found = await $this->db->execute(
            \Lara\Sql::raw('SELECT id FROM lara_accounts')
                ->then(self::tokenWhere($action, $email, $token))
                ->then(\Lara\Sql::raw(' AND expires > '))
                ->then(\Lara\Sql::value(\time())),
        );
        if (($found['rows'][0] ?? null) is null)
            throw new \Lara\HttpError(422, 'Invalid or expired token');
    }

    private static function tokenWhere(
        \Lara\AccountAction $action,
        string $email,
        mixed $token,
    ): \Lara\Sql {
        if (
            !($token is string) ||
            !\HH\Lib\Regex\matches($token, re'/^[0-9a-f]{64}$/D')
        )
            throw new \Lara\HttpError(422, 'Invalid or expired token');
        return \Lara\Sql::raw(' WHERE id = ')
            ->then(\Lara\Sql::value(\hash('sha256', $email) as string))
            ->then(\Lara\Sql::raw(' AND token_hash = '))
            ->then(\Lara\Sql::value(\hash('sha256', $token) as string))
            ->then(
                $action === \Lara\AccountAction::VERIFY
                    ? \Lara\Sql::raw(' AND password_hash IS NULL')
                    : \Lara\Sql::raw(' AND password_hash IS NOT NULL'),
            );
    }

    public async function verified(string $identity): Awaitable<bool> {
        // Password accounts are activated only after a code sent to the address
        // is redeemed. Social and example principals do not imply this proof.
        $proof = await $this->db->execute(
            \Lara\Sql::raw(
                'SELECT id FROM lara_accounts WHERE password_hash IS NOT NULL AND id = ',
            )
                ->then(\Lara\Sql::value(\hash('sha256', $identity) as string)),
        );
        return isset($proof['rows'][0]);
    }

    private static function newPassword(mixed $password): string {
        if (
            !($password is string) ||
            Str\length($password) < 12 ||
            Str\length($password) > 72 ||
            Str\contains($password, "\0")
        )
            throw
                new \Lara\HttpError(422, 'Choose a password of 12 to 72 bytes');
        return $password;
    }
    private static async function revokeSessions(
        \Lara\Transaction $tx,
        string $email,
    ): Awaitable<void> {
        await $tx->execute(
            \Lara\Sql::raw('DELETE FROM lara_account_email_changes WHERE id = ')
                ->then(\Lara\Sql::value(\hash('sha256', $email) as string)),
        );
        await $tx->execute(
            \Lara\Sql::raw('DELETE FROM lara_remember WHERE identity_hash = ')
                ->then(\Lara\Sql::value(\hash('sha256', $email) as string)),
        );
        await $tx->execute(
            \Lara\Sql::raw('DELETE FROM lara_sessions WHERE identity_hash = ')
                ->then(\Lara\Sql::value(\hash('sha256', $email) as string)),
        );
    }
    public async function requestEmailChange(
        \Illuminate\Http\Request $request,
        string $email,
        string $password,
        (function(\Lara\Transaction, string): Awaitable<void>) $send,
    ): Awaitable<void> {
        $current = await (new \Lara\BrowserAuth($this->db))->user($request);
        if ($current === $email)
            throw new \Lara\HttpError(422, 'Enter a different email address');
        $id = \hash('sha256', $current) as string;
        $target = \hash('sha256', $email) as string;
        $select = self::passwordQuery($id);
        $saved = await self::passwordHash($this->db, $select);
        if (
            !\Lara\Hashing::configured()->check($password, $saved) ||
            $saved is null
        )
            throw new \Lara\HttpError(401, 'Invalid credentials');
        if (
            await self::passwordHash($this->db, self::passwordQuery($target))
                is nonnull
        )
            throw new \Lara\HttpError(409, 'Email address unavailable');
        await $this->db->transaction(
            async $tx ==> {
                $locked = await self::passwordHash($tx, $select);
                $identity = await (new \Lara\BrowserAuth($tx))->user($request);
                if ($locked !== $saved || $identity !== $current)
                    throw new \Lara\HttpError(401, 'Invalid credentials');
                $token = SecureRandom\string(64, '0123456789abcdef');
                $fields = dict[
                    'email_hash' => $target,
                    'token_hash' => \hash('sha256', $token) as string,
                    'expires' => \time() + 1800,
                ];
                $row = $fields;
                $row['id'] = $id;
                await \Lara\Writes::insert(
                    $tx,
                    'lara_account_email_changes',
                    vec[$row],
                    $fields,
                );
                await $send($tx, $token);
            },
            1,
            $this->db->dialect() === \Lara\Dialect::SQLITE,
        );
    }

    public async function checkEmailChange(
        string $current,
        string $email,
        mixed $token,
    ): Awaitable<void> {
        await self::assertEmailChange($this->db, $current, $email, $token);
    }

    private static async function assertEmailChange(
        \Lara\Executor $db,
        string $current,
        string $email,
        mixed $token,
    ): Awaitable<void> {
        if (
            !($token is string) ||
            !\HH\Lib\Regex\matches($token, re'/^[0-9a-f]{64}$/D')
        )
            throw new \Lara\HttpError(422, 'Invalid or expired email change');
        $select = \Lara\Sql::raw(
            'SELECT id FROM lara_account_email_changes WHERE id = ',
        )
            ->then(\Lara\Sql::value(\hash('sha256', $current) as string))
            ->then(\Lara\Sql::raw(' AND email_hash = '))
            ->then(\Lara\Sql::value(\hash('sha256', $email) as string))
            ->then(\Lara\Sql::raw(' AND token_hash = '))
            ->then(\Lara\Sql::value(\hash('sha256', $token) as string))
            ->then(\Lara\Sql::raw(' AND expires > '))
            ->then(\Lara\Sql::value(\time()));
        if ($db is \Lara\Transaction && $db->dialect() === \Lara\Dialect::MYSQL)
            $select = $select->then(\Lara\Sql::raw(' FOR UPDATE'));
        $result = await $db->execute($select);
        if (!isset($result['rows'][0]))
            throw new \Lara\HttpError(422, 'Invalid or expired email change');
    }

    public async function confirmEmailChange(
        \Illuminate\Http\Request $request,
        string $email,
        mixed $token,
    ): Awaitable<\Illuminate\Http\Response> {
        $current = await (new \Lara\BrowserAuth($this->db))->user($request);
        $oldId = \hash('sha256', $current) as string;
        $newId = \hash('sha256', $email) as string;
        return await $this->db->transaction(
            async $tx ==> {
                $auth = new \Lara\BrowserAuth($tx);
                $password =
                    await self::passwordHash($tx, self::passwordQuery($oldId));
                $identity = await $auth->user($request);
                if ($password is null || $identity !== $current)
                    throw new \Lara\HttpError(401, 'Authentication required');
                await self::assertEmailChange($tx, $current, $email, $token);
                // Lock or create the destination to serialize claims from registration
                // and from other accounts changing to the same address.
                await \Lara\Writes::insert(
                    $tx,
                    'lara_accounts',
                    vec[dict['id' => $newId]],
                    dict['id' => $newId],
                );
                $claimed = await $tx->execute(
                    \Lara\Sql::raw('UPDATE lara_accounts SET password_hash = ')
                        ->then(\Lara\Sql::value($password))
                        ->then(
                            \Lara\Sql::raw(
                                ', token_hash = NULL, expires = NULL WHERE id = ',
                            ),
                        )
                        ->then(\Lara\Sql::value($newId))
                        ->then(\Lara\Sql::raw(' AND password_hash IS NULL')),
                );
                if ($claimed['affected'] !== 1)
                    throw new \Lara\HttpError(409, 'Email address unavailable');
                await self::revokeSessions($tx, $current);
                await $tx->execute(
                    \Lara\Sql::raw(
                        'DELETE FROM lara_api_tokens WHERE principal = ',
                    )
                        ->then(\Lara\Sql::value($current)),
                );
                await $tx->execute(
                    \Lara\Sql::raw('DELETE FROM lara_accounts WHERE id = ')
                        ->then(\Lara\Sql::value($oldId)),
                );
                return await $auth->login(
                    $request,
                    $email,
                    isset($request->cookies[\Lara\RememberLogin::COOKIE]),
                );
            },
            1,
            $this->db->dialect() === \Lara\Dialect::SQLITE,
        );
    }

    private static function passwordQuery(string $id): \Lara\Sql {
        return \Lara\Sql::raw(
            'SELECT password_hash FROM lara_accounts WHERE id = ',
        )
            ->then(\Lara\Sql::value($id));
    }

    private static async function passwordHash(
        \Lara\Executor $db,
        \Lara\Sql $select,
    ): Awaitable<?string> {
        if ($db is \Lara\Transaction && $db->dialect() === \Lara\Dialect::MYSQL)
            $select = $select->then(\Lara\Sql::raw(' FOR UPDATE'));
        $result = await $db->execute($select);
        return ($result['rows'][0]['password_hash'] ?? null) as ?string;
    }

    public async function logoutOtherDevices(
        \Illuminate\Http\Request $request,
        string $password,
    ): Awaitable<void> {
        $identity = await (new \Lara\BrowserAuth($this->db))->user($request);
        $identityHash = \hash('sha256', $identity) as string;
        $select = self::passwordQuery($identityHash);
        $saved = await self::passwordHash($this->db, $select);
        if (
            !\Lara\Hashing::configured()->check($password, $saved) ||
            $saved is null
        )
            throw new \Lara\HttpError(401, 'Invalid credentials');
        await $this->db->transaction(
            async $tx ==> {
                $locked = await self::passwordHash($tx, $select);
                if ($locked !== $saved)
                    throw new \Lara\HttpError(401, 'Invalid credentials');
                if (
                    await (new \Lara\BrowserAuth($tx))->user($request) !==
                        $identity
                )
                    throw new \Lara\HttpError(401, 'Authentication required');
                $current = \hash(
                    'sha256',
                    $request->cookies['__Host-lara'] ?? '',
                ) as string;
                $owner = \Lara\Sql::raw(' WHERE identity_hash = ')->then(
                    \Lara\Sql::value($identityHash),
                );
                await $tx->execute(
                    \Lara\Sql::raw('DELETE FROM lara_remember')->then($owner)
                        ->then(\Lara\Sql::raw(' AND session_id <> '))
                        ->then(\Lara\Sql::value($current)),
                );
                await $tx->execute(
                    \Lara\Sql::raw('DELETE FROM lara_sessions')->then($owner)
                        ->then(\Lara\Sql::raw(' AND id <> '))
                        ->then(\Lara\Sql::value($current)),
                );
            },
            1,
            $this->db->dialect() === \Lara\Dialect::SQLITE,
        );
    }

    public async function changePassword(
        \Illuminate\Http\Request $request,
        string $current,
        mixed $new,
    ): Awaitable<\Illuminate\Http\Response> {
        $email = await (new \Lara\BrowserAuth($this->db))->user($request);
        return await $this->authenticate(
            $request,
            $email,
            $current,
            isset($request->cookies[\Lara\RememberLogin::COOKIE]),
            self::newPassword($new),
        );
    }

    public async function login(
        \Illuminate\Http\Request $request,
        string $email,
        string $password,
        bool $remember = false,
    ): Awaitable<\Illuminate\Http\Response> {
        return await $this->authenticate(
            $request,
            $email,
            $password,
            $remember,
            null,
        );
    }
    private async function authenticate(
        \Illuminate\Http\Request $request,
        string $email,
        string $password,
        bool $remember,
        ?string $new,
    ): Awaitable<\Illuminate\Http\Response> {
        $select = self::passwordQuery(\hash('sha256', $email) as string);
        $saved = await self::passwordHash($this->db, $select);
        $hasher = \Lara\Hashing::configured();
        if (!$hasher->check($password, $saved) || $saved is null)
            throw new \Lara\HttpError(401, 'Invalid credentials');
        $replace = $new is nonnull || $hasher->needsRehash($saved)
            ? $hasher->make($new ?? $password)
            : null;
        return await $this->db->transaction(
            async $tx ==> {
                $locked = await self::passwordHash($tx, $select);
                if ($locked !== $saved)
                    throw new \Lara\HttpError(401, 'Invalid credentials');
                if ($replace is nonnull) {
                    await $tx->execute(
                        \Lara\Sql::raw(
                            'UPDATE lara_accounts SET password_hash = ',
                        )
                            ->then(\Lara\Sql::value($replace))
                            ->then(
                                \Lara\Sql::raw(
                                    ', token_hash = NULL, expires = NULL WHERE id = ',
                                ),
                            )
                            ->then(\Lara\Sql::value(
                                \hash('sha256', $email) as string,
                            )),
                    );
                    await self::revokeSessions($tx, $email);
                }
                return await (new \Lara\BrowserAuth($tx))->login(
                    $request,
                    $email,
                    $remember,
                );
            },
            1,
            $this->db->dialect() === \Lara\Dialect::SQLITE,
        );
    }
}
