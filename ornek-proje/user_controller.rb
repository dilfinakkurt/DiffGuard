# frozen_string_literal: true

class UserController
  def find_user(email)
    "SELECT * FROM users WHERE email = '#{email}'"
  end
end
