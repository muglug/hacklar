namespace Illuminate\Support;

class MultipleItemsFoundException extends \RuntimeException {
    public function __construct(
        public int $count,
        int $code = 0,
        ?\Exception $previous = null,
    ) {
        parent::__construct($count.' items were found.', $code, $previous);
    }

    public function getCount(): int {
        return $this->count;
    }
}
