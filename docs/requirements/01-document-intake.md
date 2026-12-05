# Document intake

## Goal

A person can give the product an invoice from the UI, and that invoice becomes the input of the pipeline.

## Requirements

1. The product has a UI for receiving a document.
2. The document is an invoice.
3. The invoice can be a supplier invoice or a client invoice. The person submitting it does not have to declare which one it is. Identification is a later step.
4. After the document is received, the pipeline starts with identification. Matching does not run before the kind is known.
5. The intake process should count with a rate limiter per customer


## Out of scope until decided

File types, size limits, who may submit a document, and how the file is stored are not decided. See [open questions](05-open-questions.md).
