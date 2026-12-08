namespace Illuminate\Console\View;

enum TaskResult: int {
    Success = 1;
    Failure = 2;
    Skipped = 3;
}
