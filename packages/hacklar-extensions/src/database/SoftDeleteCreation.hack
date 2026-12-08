namespace Hacklar;

use namespace HH\Lib\Str;

abstract final class SoftDeleteCreation {
    public static async function run<TModel as nonnull>(
        bool $findFirst,
        (function(bool): Awaitable<?TModel>) $find,
        (function(): Awaitable<TModel>) $create,
        (function(TModel): Awaitable<bool>) $restore,
    ): Awaitable<TModel> {
        $model = null;
        if ($findFirst) $model = await $find(false);
        if ($model is null) {
            try {
                $model = await $create();
            } catch (\Throwable $error) {
                if (!self::isDuplicateKey($error)) throw $error;
                $model = await $find(true);
                if ($model is null) throw $error;
            }
        }
        await $restore($model);
        return $model;
    }

    public static function isDuplicateKey(\Throwable $error): bool {
        if ($error is \Illuminate\Database\UniqueConstraintViolationException)
            return true;
        if ($error is \Illuminate\Database\QueryException) {
            $previous = $error->getPrevious();
            return $previous is nonnull && self::isDuplicateKey($previous);
        }
        if ($error is \AsyncMysqlQueryException)
            return $error->getResult()->mysql_errno() === 1062;
        if (!($error is \PDOException)) return false;
        $details = $error->errorInfo;
        if (!($details is vec<_>) || ($details[0] ?? null) !== '23000')
            return false;
        $code = $details[1] ?? null;
        $message = $details[2] ?? null;
        // PDO can report the generic SQLite constraint code (19).
        return $code === 1555 ||
            $code === 2067 ||
            (
                $code === 19 &&
                $message is string &&
                Str\starts_with($message, 'UNIQUE constraint failed:')
            );
    }
}
