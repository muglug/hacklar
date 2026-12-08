namespace Illuminate\Contracts\Database;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract; applications bind their own detectors. */
interface ConcurrencyErrorDetector {
    public function causedByConcurrencyError(\Throwable $e): bool;
}
