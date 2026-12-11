variable "owner" {
  description = "Name of the simulated GitHub organization."
  type        = string
  default     = "hoo-workshop"
}

# Same shape as terraform/github, so the two can be compared side by side.
variable "repositories" {
  description = "Repositories to \"create\", keyed by repository name."
  type = map(object({
    description = string
    visibility  = optional(string, "private")
    topics      = optional(list(string), [])
  }))
}
