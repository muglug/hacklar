namespace Illuminate\Database;

final class SQLiteDatabaseDoesNotExistException
    extends \InvalidArgumentException {
    public string $path;

    public function __construct(string $path) {
        parent::__construct(
            'Database file at path ['.
            $path.
            '] does not exist. Ensure this is an absolute path to the database.',
        );
        $this->path = $path;
    }
}
