this is the `swiftly_companion` project of Ecole 42's Advanced Curriculum. This is a solo project done by mturgeon


# Goal

Create a mobile app that interacts with the Ecole 42 API (https://api.intra.42.fr/apidoc). 

# Mandatory part

Paraphrase of the subject's documentation:
- app must have at least 2 views
- all error cases handled
- 2nd view must display login information if the login exists
- "profile page" with:
  - at least 4 details for the user (login, email, mobile, level, lcation, wallet, evaluations, etc)
  - user's skills with level and percentage
  - projects the user completed including failed ones
- app must navigate back to first view
- use flexible or modern layout tecchnique --> correct display on different screen sizes and mobile platforms
- no token creation for each query

### Bonus

recreate token at expiration date --> token refresh mechanics

# rough architecture

Cloudlfare worker for backend (typescript): client secret holder for OAuth2 process. Maybe quick database for small peristence or small extra functionalities.

Flutter frontend.

# TODO

- ~~OAuth2 + cloudflare worker~~
- ~~refresh token mechanics~~
- API wrapper on client (~~requests, errors, retries~~; pagination not done yet)
- ~~login page~~
- ~~top banner: my login (opens my profile) + logout~~
- ~~user profile page with all elems~~ (design choices in `zzz_my_doc.md`)
- ~~search screen: type a login, open its profile~~
- find the other feature for the 2nd page
  - match users with projects based on skills/levels/centers of interests ?
  - project tinder: based on filtered level / skills, cards with projects overviews, what it's good for or not, etc