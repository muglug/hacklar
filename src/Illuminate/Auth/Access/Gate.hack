namespace Illuminate\Auth\Access;
// The same typed policy can be used in route middleware, jobs, or services.
final class Gate<T> {
  public function __construct(private (function(string, T): bool) $allows) {}
  public function authorize(string $identity, T $resource): void {
    $allows = $this->allows;
    if (!$allows($identity, $resource))
      throw new \Lara\HttpError(403, 'Forbidden');
  }
}
