namespace Lara;

// The same typed policy can be used in route middleware, jobs, or services.
final class Gate<T> {
  public function __construct(private (function(string, T): bool) $allows) {}
  public function authorize(string $identity, T $resource): void {
    $allows = $this->allows;
    if (!$allows($identity, $resource)) throw new HttpError(403, 'Forbidden');
  }
}

// A null identity represents a guest. A policy returns null to allow the
// action or an HttpError to preserve the denial's public status and message.
final class Ability<TUser, TResource> {
  public function __construct(
    private (function(?TUser, TResource): Awaitable<?HttpError>) $policy,
    private ?(function(?TUser, TResource): Awaitable<?bool>) $before = null,
  ) {}

  private async function denial(
    ?TUser $user,
    TResource $resource,
  ): Awaitable<?HttpError> {
    $before = $this->before;
    if ($before is nonnull) {
      $override = await $before($user, $resource);
      if ($override is nonnull)
        return $override ? null : new HttpError(403, 'Forbidden');
    }
    $check = $this->policy;
    return await $check($user, $resource);
  }

  public async function allows(
    ?TUser $user,
    TResource $resource,
  ): Awaitable<bool> {
    return (await $this->denial($user, $resource)) is null;
  }

  public async function authorize(
    ?TUser $user,
    TResource $resource,
  ): Awaitable<void> {
    $denial = await $this->denial($user, $resource);
    if ($denial is nonnull) throw $denial;
  }
}
