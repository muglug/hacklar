namespace Lara;

final class Transaction extends ConnectionScope {
  private vec<(function(): Awaitable<void>)> $onCommit = vec[];

  public function usesDriver(Driver $driver): bool {
    return \spl_object_hash($this->driver) === \spl_object_hash($driver);
  }

  public function savepoint<T>(
    (function(Transaction): Awaitable<T>) $work,
  ): Awaitable<T> {
    invariant($this->active, 'Transaction has finished');
    return $this->queue->run(async () ==> {
      $name = Sql::identifier('sp_'.\bin2hex(\HH\Lib\SecureRandom\string(12)));
      $release = Sql::raw('RELEASE SAVEPOINT ')->then($name);
      await $this->driver->execute(Sql::raw('SAVEPOINT ')->then($name));
      $inner = new Transaction($this->driver);
      try {
        try {
          $result = await $work($inner);
        } finally {
          $error = await $inner->finish();
        }
        if ($error is nonnull) throw $error;
        await $this->driver->execute($release);
      } catch (\Throwable $failure) {
        try {
          await $this->driver
            ->execute(Sql::raw('ROLLBACK TO SAVEPOINT ')->then($name));
          await $this->driver->execute($release);
        } catch (\Throwable $rollback) {
          $this->failure ??= $rollback;
          throw $rollback;
        }
        throw $failure;
      }
      foreach ($inner->committedActions() as $callback)
        $this->onCommit[] = $callback;
      return $result;
    });
  }

  public function afterCommit((function(): Awaitable<void>) $action): void {
    invariant($this->active, 'Transaction has finished');
    $this->onCommit[] = $action;
  }

  public function committedActions(): vec<(function(): Awaitable<void>)> {
    return $this->onCommit;
  }

  // A veto or failed listener marks the outer unit of work for rollback,
  // including when application code catches the exception.
  public async function guard<T>(
    (function(Transaction): Awaitable<T>) $action,
  ): Awaitable<T> {
    try {
      return await $action($this);
    } catch (\Throwable $error) {
      $this->failure ??= $error;
      throw $error;
    }
  }
}
