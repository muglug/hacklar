namespace Illuminate\Database\Migrations;

enum MigrationResult: int {
    Success = 1;
    Failure = 2;
    Skipped = 3;
}
