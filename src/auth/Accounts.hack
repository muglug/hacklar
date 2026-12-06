namespace Lara;

use namespace HH\Lib\{SecureRandom, Str};

enum AccountAction: string {
  VERIFY = 'verify';
  RESET = 'reset';
}

final class Accounts {
  public function __construct(private Database $db) {}
  public static function email(mixed $value): string {
    if (!($value is string))
      throw new HttpError(422, 'Expected an email address');
    $email = Str\lowercase(Str\trim($value));
    if (
      Str\length($email) > 254 ||
      \filter_var($email, \FILTER_VALIDATE_EMAIL) === false
    ) throw new HttpError(422, 'Invalid email address');
    return $email;
  }

  // Issuing a new token for an account supersedes the previous token.
  public async function issue(
    AccountAction $action,
    string $email,
  ): Awaitable<?string> {
    $id = \hash('sha256', $email) as string;
    return await $this->db->transaction(
      async $tx ==> {
        if ($action === AccountAction::VERIFY) {
          await $tx->execute(
            Sql::raw('INSERT INTO lara_accounts (id) VALUES ')
              ->then(Sql::value($id)->parens())
              ->then(
                $tx->dialect() === Dialect::MYSQL
                  ? Sql::raw(' ON DUPLICATE KEY UPDATE id = id')
                  : Sql::raw(' ON CONFLICT(id) DO NOTHING'),
              ),
          );
        }
        $token = SecureRandom\string(64, '0123456789abcdef');
        $result = await $tx->execute(
          Sql::raw('UPDATE lara_accounts SET token_hash = ')
            ->then(Sql::value(\hash('sha256', $token) as string))
            ->then(Sql::raw(', expires = '))
            ->then(Sql::value(\time() + 1800))
            ->then(Sql::raw(' WHERE id = '))
            ->then(Sql::value($id))
            ->then(
              $action === AccountAction::VERIFY
                ? Sql::raw(' AND password_hash IS NULL')
                : Sql::raw(' AND password_hash IS NOT NULL'),
            ),
        );
        return $result['affected'] === 1 ? $token : null;
      },
      $this->db->dialect() === Dialect::SQLITE,
    );
  }

  public async function finish(
    AccountAction $action,
    string $email,
    mixed $token,
    mixed $password,
  ): Awaitable<void> {
    $password = self::newPassword($password);
    $where = self::tokenWhere($action, $email, $token);
    await $this->checkToken($action, $email, $token);
    $hash = PasswordHasher::configured()->make($password);
    await $this->db->transaction(
      async $tx ==> {
        $result = await $tx->execute(
          Sql::raw('UPDATE lara_accounts SET password_hash = ')
            ->then(Sql::value($hash))
            ->then(Sql::raw(', token_hash = NULL, expires = NULL'))
            ->then($where)
            ->then(Sql::raw(' AND expires > '))
            ->then(Sql::value(\time())),
        );
        if ($result['affected'] !== 1)
          throw new HttpError(422, 'Invalid or expired token');
        await self::revokeSessions($tx, $email);
      },
      $this->db->dialect() === Dialect::SQLITE,
    );
  }

  public async function checkToken(
    AccountAction $action,
    string $email,
    mixed $token,
  ): Awaitable<void> {
    $found = await $this->db->execute(
      Sql::raw('SELECT id FROM lara_accounts')
        ->then(self::tokenWhere($action, $email, $token))
        ->then(Sql::raw(' AND expires > '))
        ->then(Sql::value(\time())),
    );
    if (($found['rows'][0] ?? null) is null)
      throw new HttpError(422, 'Invalid or expired token');
  }

  private static function tokenWhere(
    AccountAction $action,
    string $email,
    mixed $token,
  ): Sql {
    if (
      !($token is string) ||
      !\HH\Lib\Regex\matches($token, re'/^[0-9a-f]{64}$/D')
    )
      throw new HttpError(422, 'Invalid or expired token');
    return Sql::raw(' WHERE id = ')
      ->then(Sql::value(\hash('sha256', $email) as string))
      ->then(Sql::raw(' AND token_hash = '))
      ->then(Sql::value(\hash('sha256', $token) as string))
      ->then(
        $action === AccountAction::VERIFY
          ? Sql::raw(' AND password_hash IS NULL')
          : Sql::raw(' AND password_hash IS NOT NULL'),
      );
  }

  public async function verified(string $identity): Awaitable<bool> {
    // Password accounts are activated only after a code sent to the address
    // is redeemed. Social and example principals do not imply this proof.
    $proof = await $this->db->execute(
      Sql::raw(
        'SELECT id FROM lara_accounts WHERE password_hash IS NOT NULL AND id = ',
      )
        ->then(Sql::value(\hash('sha256', $identity) as string)),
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
      throw new HttpError(422, 'Choose a password of 12 to 72 bytes');
    return $password;
  }
  private static async function revokeSessions(
    Transaction $tx,
    string $email,
  ): Awaitable<void> {
    await $tx->execute(
      Sql::raw('DELETE FROM lara_account_email_changes WHERE id = ')->then(
        Sql::value(\hash('sha256', $email) as string),
      ),
    );
    await $tx->execute(
      Sql::raw('DELETE FROM lara_remember WHERE identity_hash = ')->then(
        Sql::value(\hash('sha256', $email) as string),
      ),
    );
    await $tx->execute(
      Sql::raw('DELETE FROM lara_sessions WHERE identity_hash = ')->then(
        Sql::value(\hash('sha256', $email) as string),
      ),
    );
  }
  public async function requestEmailChange(
    Request $request,
    string $email,
    string $password,
    (function(Transaction, string): Awaitable<void>) $send,
  ): Awaitable<void> {
    $current = await (new BrowserAuth($this->db))->user($request);
    if ($current === $email)
      throw new HttpError(422, 'Enter a different email address');
    $id = \hash('sha256', $current) as string;
    $target = \hash('sha256', $email) as string;
    $select = self::passwordQuery($id);
    $saved = await self::passwordHash($this->db, $select);
    if (
      !PasswordHasher::configured()->check($password, $saved) || $saved is null
    )
      throw new HttpError(401, 'Invalid credentials');
    if (
      await self::passwordHash($this->db, self::passwordQuery($target))
        is nonnull
    )
      throw new HttpError(409, 'Email address unavailable');
    await $this->db->transaction(
      async $tx ==> {
        $locked = await self::passwordHash($tx, $select);
        $identity = await (new BrowserAuth($tx))->user($request);
        if ($locked !== $saved || $identity !== $current)
          throw new HttpError(401, 'Invalid credentials');
        $token = SecureRandom\string(64, '0123456789abcdef');
        $fields = dict[
          'email_hash' => $target,
          'token_hash' => \hash('sha256', $token) as string,
          'expires' => \time() + 1800,
        ];
        $row = $fields;
        $row['id'] = $id;
        await Writes::insert(
          $tx,
          'lara_account_email_changes',
          vec[$row],
          $fields,
        );
        await $send($tx, $token);
      },
      $this->db->dialect() === Dialect::SQLITE,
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
    Executor $db,
    string $current,
    string $email,
    mixed $token,
  ): Awaitable<void> {
    if (
      !($token is string) ||
      !\HH\Lib\Regex\matches($token, re'/^[0-9a-f]{64}$/D')
    )
      throw new HttpError(422, 'Invalid or expired email change');
    $select = Sql::raw('SELECT id FROM lara_account_email_changes WHERE id = ')
      ->then(Sql::value(\hash('sha256', $current) as string))
      ->then(Sql::raw(' AND email_hash = '))
      ->then(Sql::value(\hash('sha256', $email) as string))
      ->then(Sql::raw(' AND token_hash = '))
      ->then(Sql::value(\hash('sha256', $token) as string))
      ->then(Sql::raw(' AND expires > '))
      ->then(Sql::value(\time()));
    if ($db is Transaction && $db->dialect() === Dialect::MYSQL)
      $select = $select->then(Sql::raw(' FOR UPDATE'));
    $result = await $db->execute($select);
    if (!isset($result['rows'][0]))
      throw new HttpError(422, 'Invalid or expired email change');
  }

  public async function confirmEmailChange(
    Request $request,
    string $email,
    mixed $token,
  ): Awaitable<Response> {
    $current = await (new BrowserAuth($this->db))->user($request);
    $oldId = \hash('sha256', $current) as string;
    $newId = \hash('sha256', $email) as string;
    return await $this->db->transaction(
      async $tx ==> {
        $auth = new BrowserAuth($tx);
        $password = await self::passwordHash($tx, self::passwordQuery($oldId));
        $identity = await $auth->user($request);
        if ($password is null || $identity !== $current)
          throw new HttpError(401, 'Authentication required');
        await self::assertEmailChange($tx, $current, $email, $token);
        // Lock or create the destination to serialize claims from registration
        // and from other accounts changing to the same address.
        await Writes::insert(
          $tx,
          'lara_accounts',
          vec[dict['id' => $newId]],
          dict['id' => $newId],
        );
        $claimed = await $tx->execute(
          Sql::raw('UPDATE lara_accounts SET password_hash = ')
            ->then(Sql::value($password))
            ->then(Sql::raw(', token_hash = NULL, expires = NULL WHERE id = '))
            ->then(Sql::value($newId))
            ->then(Sql::raw(' AND password_hash IS NULL')),
        );
        if ($claimed['affected'] !== 1)
          throw new HttpError(409, 'Email address unavailable');
        await self::revokeSessions($tx, $current);
        await $tx->execute(
          Sql::raw('DELETE FROM lara_api_tokens WHERE principal = ')->then(
            Sql::value($current),
          ),
        );
        await $tx->execute(
          Sql::raw('DELETE FROM lara_accounts WHERE id = ')->then(
            Sql::value($oldId),
          ),
        );
        return await $auth->login(
          $request,
          $email,
          isset($request->cookies[RememberLogin::COOKIE]),
        );
      },
      $this->db->dialect() === Dialect::SQLITE,
    );
  }

  private static function passwordQuery(string $id): Sql {
    return Sql::raw('SELECT password_hash FROM lara_accounts WHERE id = ')
      ->then(Sql::value($id));
  }

  private static async function passwordHash(
    Executor $db,
    Sql $select,
  ): Awaitable<?string> {
    if ($db is Transaction && $db->dialect() === Dialect::MYSQL)
      $select = $select->then(Sql::raw(' FOR UPDATE'));
    $result = await $db->execute($select);
    return ($result['rows'][0]['password_hash'] ?? null) as ?string;
  }

  public async function logoutOtherDevices(
    Request $request,
    string $password,
  ): Awaitable<void> {
    $identity = await (new BrowserAuth($this->db))->user($request);
    $identityHash = \hash('sha256', $identity) as string;
    $select = self::passwordQuery($identityHash);
    $saved = await self::passwordHash($this->db, $select);
    if (
      !PasswordHasher::configured()->check($password, $saved) || $saved is null
    )
      throw new HttpError(401, 'Invalid credentials');
    await $this->db->transaction(
      async $tx ==> {
        $locked = await self::passwordHash($tx, $select);
        if ($locked !== $saved)
          throw new HttpError(401, 'Invalid credentials');
        if (await (new BrowserAuth($tx))->user($request) !== $identity)
          throw new HttpError(401, 'Authentication required');
        $current = \hash('sha256', $request->cookies['__Host-lara'] ?? '')
          as string;
        $owner =
          Sql::raw(' WHERE identity_hash = ')->then(Sql::value($identityHash));
        await $tx->execute(
          Sql::raw('DELETE FROM lara_remember')->then($owner)
            ->then(Sql::raw(' AND session_id <> '))
            ->then(Sql::value($current)),
        );
        await $tx->execute(
          Sql::raw('DELETE FROM lara_sessions')->then($owner)
            ->then(Sql::raw(' AND id <> '))
            ->then(Sql::value($current)),
        );
      },
      $this->db->dialect() === Dialect::SQLITE,
    );
  }

  public async function changePassword(
    Request $request,
    string $current,
    mixed $new,
  ): Awaitable<Response> {
    $email = await (new BrowserAuth($this->db))->user($request);
    return await $this->authenticate(
      $request,
      $email,
      $current,
      isset($request->cookies[RememberLogin::COOKIE]),
      self::newPassword($new),
    );
  }

  public async function login(
    Request $request,
    string $email,
    string $password,
    bool $remember = false,
  ): Awaitable<Response> {
    return
      await $this->authenticate($request, $email, $password, $remember, null);
  }
  private async function authenticate(
    Request $request,
    string $email,
    string $password,
    bool $remember,
    ?string $new,
  ): Awaitable<Response> {
    $select = self::passwordQuery(\hash('sha256', $email) as string);
    $saved = await self::passwordHash($this->db, $select);
    $hasher = PasswordHasher::configured();
    if (!$hasher->check($password, $saved) || $saved is null)
      throw new HttpError(401, 'Invalid credentials');
    $replace = $new is nonnull || $hasher->needsRehash($saved)
      ? $hasher->make($new ?? $password)
      : null;
    return await $this->db->transaction(
      async $tx ==> {
        $locked = await self::passwordHash($tx, $select);
        if ($locked !== $saved)
          throw new HttpError(401, 'Invalid credentials');
        if ($replace is nonnull) {
          await $tx->execute(
            Sql::raw('UPDATE lara_accounts SET password_hash = ')
              ->then(Sql::value($replace))
              ->then(
                Sql::raw(', token_hash = NULL, expires = NULL WHERE id = '),
              )
              ->then(Sql::value(\hash('sha256', $email) as string)),
          );
          await self::revokeSessions($tx, $email);
        }
        return await (new BrowserAuth($tx))->login($request, $email, $remember);
      },
      $this->db->dialect() === Dialect::SQLITE,
    );
  }
}
