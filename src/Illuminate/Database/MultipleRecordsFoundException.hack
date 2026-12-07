namespace Illuminate\Database;

final class MultipleRecordsFoundException extends \RuntimeException {
    public function __construct(
        public int $count,
        int $code = 0,
        ?\Exception $previous = null,
    ) {
        parent::__construct($count.' records were found.', $code, $previous);
    }

    public function getCount(): int {
        return $this->count;
    }
}
