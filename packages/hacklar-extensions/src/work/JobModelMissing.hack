namespace Hacklar;

final class JobModelMissing extends \RuntimeException {
    public function __construct(public string $model, public mixed $key) {
        parent::__construct('Queued model no longer exists: '.$model);
    }
}
