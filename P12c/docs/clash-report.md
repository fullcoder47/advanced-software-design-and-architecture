# Version-vector experiment record
Confirmed reservation starts version {}. PUT with basedOn {} and specialRequest Quiet room -> 200, {A:1}. PUT different text with {} -> 409 VersionStale. PUT with {B:1} -> 409 EditClash, both saved in clashes. Actual: pending.
Inspect reservations.special_request, version and clashes. A missing counter is 0; concurrent edits each contain something the other lacks. The server increments A after an accepted merge. Only special request is editable offline.
