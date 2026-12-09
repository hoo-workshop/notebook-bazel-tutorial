variable "owner" {
  description = "GitHub organization that owns the repositories."
  type        = string
  default     = "hoo-workshop"
}

variable "repositories" {
  description = "Repositories to manage, keyed by repository name."
  type = map(object({
    description = string
    visibility  = optional(string, "private")
    topics      = optional(list(string), [])
  }))

  validation {
    condition     = alltrue([for r in values(var.repositories) : contains(["public", "private", "internal"], r.visibility)])
    error_message = "visibility must be public, private or internal."
  }
}
