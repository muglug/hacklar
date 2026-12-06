namespace Lara;

use namespace HH\Lib\{IO, Str};

abstract final class FileTransfer {
  public static async function pipe(
    IO\ReadHandle $source,
    IO\WriteHandle $destination,
    ?int $limit = null,
  ): Awaitable<void> {
    invariant($limit is null || $limit >= 0, 'Invalid storage size limit');
    $size = 0;
    while (true) {
      $chunk = await $source->readAllowPartialSuccessAsync(65536);
      if ($chunk === '') return;
      $size += Str\length($chunk);
      if ($limit is nonnull && $size > $limit)
        throw new HttpError(413, 'File is too large');
      await $destination->writeAllAsync($chunk);
    }
  }

  public static async function copy(
    StorageDisk $from,
    string $source,
    StorageDisk $to,
    string $destination,
    bool $move = false,
  ): Awaitable<void> {
    if ($from is LocalDisk && $to is LocalDisk) {
      $from->transferTo($source, $to, $destination, $move);
      return;
    }
    if (
      \spl_object_hash($from) === \spl_object_hash($to) &&
      $source === $destination
    ) {
      invariant(await $from->stat($source) is nonnull, 'Source file missing');
      return;
    }
    if ($from is S3Disk && \spl_object_hash($from) === \spl_object_hash($to))
      await $from->copyObject($source, $destination);
    else {
      $handle = await $from->readStream($source);
      invariant($handle is nonnull, 'Source file missing');
      using ($handle->closeWhenDisposed()) {
        await $to->writeStream($destination, $handle);
      }
    }
    if ($move) await $from->delete($source);
  }
}
