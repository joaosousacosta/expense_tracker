# Receipts

Every entry can have one receipt, attached on the entry's page. A new one replaces it, and deleting the entry or its category deletes it.

- **Files:** JPEG, PNG, WebP or PDF, up to 10 MB, and 20 uploads per 10 minutes for each user. The type is read from the content: the file's name and the type sent by the browser are ignored. The original name is not kept.
- **Access:** Active Storage's own routes serve a file to anyone who has its URL, so they are turned off (`draw_routes = false`). `ReceiptsController` is the only way to a receipt, and looks it up through the signed-in user.
- **Storage:** files are not encrypted in `storage/`, like the entries in the database. Protecting a stolen disk is left to disk encryption.
- **Missing files:** if a file is no longer in `storage/`, for example after restoring only the database, opening the receipt goes back to the entry with a message. It can be attached again or removed there. The entry's page doesn't check beforehand, so the thumbnail may still show or be a broken image.
- **Damaged files:** opening a receipt compares the file with the checksum saved when it was attached. If they differ, it goes back to the entry with a message instead of showing half a receipt as if it were whole. **Download** still sends the file as it is, without a warning, because it may be the only copy. The thumbnail is made once, so it can look fine while the file isn't, or be a broken image if the file was damaged before that.

## Photos

Photos are re-encoded with libvips when they are uploaded: turned upright, reduced to 3000 pixels on the longest side and saved without the location, phone model or other metadata. The original is not kept, and quality drops slightly.

Some images are built to be small files that take a lot of memory or time to open, so:

- images over 50 megapixels are rejected from their header, before anything is decoded;
- JPEGs with more than 100 scans are rejected (a normal progressive one has about ten);
- each server process re-encodes one upload at a time.

The 10 MB limit is for the upload. A noisy PNG can come out a little larger.

## PDFs

PDFs are kept as uploaded, metadata included, and have no thumbnail. Making one would mean parsing untrusted PDFs on the server.
