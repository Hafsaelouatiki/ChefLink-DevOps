export interface ApiChef {
  id: string | number
  name?: string
  email?: string
  specialite?: string
  restaurant?: string
  ville?: string
  photo?: string
  bio?: string
  experience?: number
  certification?: string
  badge?: string
  badges?: string[]
  followers?: (string | number)[]
  following?: (string | number)[]
}

export interface ApiMessage {
  id: string | number
  fromEmail: string
  toEmail: string
  content: string
  createdAt: string
}
